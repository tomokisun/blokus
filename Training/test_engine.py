import json
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import numpy as np
import torch
from torch.nn import functional as F

import arena
from dataset import record
import engine
from network import KadoNet
from RunPod import iteration, job, pack
from targets import training_mode, transfer, visit_counts
from train import policy_loss


class Targets(unittest.TestCase):
    def test_each_row_uses_its_own_counts_or_the_original_label(self):
        predictions = torch.tensor([[2., -1.], [-1., 3.], [1., 0.]])
        targets = torch.tensor([1, 1, 0])
        visits = torch.tensor([[3., 1.], [0., 0.], [5., 5.]])
        expected = F.cross_entropy(predictions, torch.tensor([[.75, .25], [0., 1.], [.5, .5]]), reduction="none")
        torch.testing.assert_close(policy_loss(predictions, targets, visits), expected)
        torch.testing.assert_close(policy_loss(predictions, targets, None),
                                   F.cross_entropy(predictions, targets, reduction="none"))

    def test_a_visit_outside_the_shortlist_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "visits.bin"
            rows = np.zeros(1, dtype=record)
            rows["legal"] = 3
            counts = np.zeros((1, 32), dtype="<u4")
            counts[0, 3] = 1
            path.write_bytes(b"KADOVS01" + counts.tobytes())
            with self.assertRaises(ValueError):
                visit_counts(path, rows, SimpleNamespace(size=1, device="cpu"))
            path.write_bytes(b"KADOVS01")
            with self.assertRaises(ValueError):
                visit_counts(path, rows, SimpleNamespace(size=1, device="cpu"))

    def test_an_expanded_tower_starts_at_the_parent_function(self):
        torch.manual_seed(45)
        parent = dict(width=8, blocks=1, ownership=True)
        child = dict(width=12, blocks=2, ownership=True)
        a = KadoNet(**parent).eval()
        b = KadoNet(**child).eval()
        transfer(b, dict(architecture=parent, weights=a.state_dict()), child)
        board = torch.zeros(3, 24, 20, 20)
        context = torch.randn(3, 208)
        with torch.inference_mode():
            torch.testing.assert_close(a(board, context), b(board, context), atol=1e-5, rtol=1e-5)

    def test_restored_affine_parameters_keep_the_identity_statistics(self):
        model = KadoNet(width=8, blocks=1, ownership=True)
        training_mode(model, True)
        self.assertFalse(model.stem[1].training)
        self.assertTrue(model.stem[1].bias.requires_grad)
        training_mode(model, False)
        self.assertTrue(model.stem[1].training)

    def test_training_with_autocast_does_not_unlock_low_precision_selfplay(self):
        with self.assertRaises(ValueError):
            engine.execute(None, dtype=torch.bfloat16)


class PredictionContract(unittest.TestCase):
    def test_selfplay_scores_keep_the_ownership_contribution_without_copying_the_maps(self):
        torch.manual_seed(48)
        model = KadoNet(width=8, blocks=1, ownership=True).eval()
        board = torch.zeros(4, 24, 20, 20)
        board[0, 0, :, 3] = 1
        context = torch.randn(4, 208)
        with torch.inference_mode():
            complete = model(board, context)
            scores, ownership, projected = model.predictions(board, context, project=False)
        self.assertEqual(complete.shape, (4, 2025))
        self.assertEqual(ownership.shape, (4, 5, 20, 20))
        self.assertIsNone(projected)
        torch.testing.assert_close(scores, complete[:, :1225], atol=0, rtol=0)

    def test_a_smaller_batch_cannot_see_prior_rows_in_the_shared_input_buffer(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "example.pt"
            settings = dict(width=8, blocks=1, ownership=True)
            model = KadoNet(**settings)
            torch.save(dict(architecture=settings, weights=model.state_dict()), path)
            inference = engine.Models([path], torch.device("cpu"), 32, torch.float32)
            words = np.zeros((17, 608), np.int32)
            words[:9, 12] = 1
            words[9:, 400:] = np.float32(.5).view(np.int32)
            a = inference.evaluate(0, words[:9])
            inference.evaluate(0, words)
            b = inference.evaluate(0, words[:9])
            np.testing.assert_array_equal(a, b)
            self.assertEqual(inference.batch_size(9), 16)
            self.assertEqual(inference.batch_size(17), 24)


class Arena(unittest.TestCase):
    def test_smoke_results_never_select_a_winner_or_allow_short_production_gates(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            config = {"config": {"mode": "arena"}, "games": 4}
            (path / "metrics.json").write_text(json.dumps(config))
            assignments = np.eye(4, dtype=int).tolist()
            (path / "seats.jsonl").write_text("".join(json.dumps(row) + "\n" for row in assignments))
            scores = dict(zip(arena.seats, [-5, -5, -2, -4]))
            (path / "teachers.jsonl").write_text("".join(
                json.dumps(dict(index=i, scores=scores)) + "\n" for i in range(4)))
            with self.assertRaises(ValueError):
                arena.result(path)
            report = arena.result(path, smoke=True)
            self.assertNotIn("survivor", report)
            self.assertEqual(report["draws"], 2)
            self.assertEqual(report["challenger_points"], .5)
            (path / "seats.jsonl").write_text("[1,0,0,0]\n" * 4)
            with self.assertRaises(ValueError):
                arena.result(path, smoke=True)

    def test_the_production_recipe_has_fixed_teacher_and_rotation_minima(self):
        config = json.loads(Path(iteration.__file__).with_name("plan.json").read_text())
        with patch.dict(os.environ, {"RUNPOD_POD_ID": "fixture"}), patch("os.path.ismount", return_value=True):
            iteration.validate(config, False)
            for key, value in [("workers", 13), ("arena_games", 508), ("arena_games", 513),
                               ("teacher_multiplier", 2)]:
                with self.assertRaises(ValueError):
                    iteration.validate({**config, key: value}, False)


class Preservation(unittest.TestCase):
    def test_resume_rejects_changed_visits_even_with_the_same_winning_checkpoint(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            plan = dict(generations=1, seed=100, timeout_seconds=60)
            paths = ("teacher.pt", "candidate.pt", "checkpoint.pt", "data/teachers.jsonl",
                     "data/positions.bin", "data/owners.bin", "data/visits.bin",
                     "arena/teachers.jsonl", "arena/seats.jsonl")
            for name in paths:
                file = output / name
                file.parent.mkdir(exist_ok=True)
                file.write_bytes(name.encode())
            hashes = {name: iteration.digest(output / name) for name in paths}
            parent = output / "teacher.pt"
            report = dict(number=0, plan=plan, files=hashes, smoke=True, source_sha256=hashes["teacher.pt"])
            (output / "generation.json").write_text(json.dumps(report))
            iteration.verify_generation(output, parent, {**plan, "generations": 2}, 0, True)
            with self.assertRaisesRegex(ValueError, "Incompatible"):
                iteration.verify_generation(output, parent, {**plan, "seed": 101}, 0, True)
            (output / "data/visits.bin").write_bytes(b"corrupted")
            with self.assertRaisesRegex(ValueError, "visits"):
                iteration.verify_generation(output, parent, plan, 0, True)


class PodLifecycle(unittest.TestCase):
    def test_local_arguments_cannot_be_silently_ignored_by_a_pod_entry_point(self):
        with patch.object(job, "job") as dispatch, patch("sys.stderr"):
            with self.assertRaises(SystemExit):
                job.main(["--pod", "--dry-run", "--output", "temporary"])
            dispatch.assert_not_called()
            job.main(["--dry-run", "--output", "temporary"])
            self.assertEqual(dispatch.call_args.args[:2], (False, Path("temporary")))
            job.main(["--pod"])
            self.assertEqual(dispatch.call_args.args[:2], (True, Path("/workspace/kado")))


    def test_dry_run_never_sends_a_request_even_if_the_job_fails(self):
        with patch.object(job, "terminate") as terminate, patch.object(job, "execute", side_effect=RuntimeError), \
                patch.object(job.signal, "signal"):
            with self.assertRaises(RuntimeError):
                job.job(False, Path("smoke"), Path("weight"))
            terminate.assert_not_called()

    def test_success_failure_and_interrupt_all_terminate_only_the_current_pod(self):
        for failure in [None, RuntimeError("failure"), KeyboardInterrupt()]:
            with patch.dict(os.environ, {"RUNPOD_POD_ID": "fixture", "RUNPOD_API_KEY": "fixture-key"}), \
                    patch.object(job, "execute", side_effect=failure), patch.object(job.signal, "signal"), \
                    patch.object(job, "terminate") as terminate:
                try:
                    job.job(True, Path("/workspace/fixture"), Path("weight"))
                except (RuntimeError, KeyboardInterrupt):
                    self.assertIsNotNone(failure)
                terminate.assert_called_once_with("fixture", "fixture-key")

    def test_termination_retries_server_failures_and_never_uses_stop(self):
        connect = Mock()
        client = connect.return_value
        client.getresponse.side_effect = [SimpleNamespace(status=v) for v in [503, 204]]
        job.terminate("fixture", "local", connect=connect, pause=lambda _: None)
        self.assertEqual(client.request.call_count, 2)
        for call in client.request.call_args_list:
            self.assertEqual(call.args, ("DELETE", "/v2/pods/fixture"))
        with self.assertRaises(ValueError):
            job.terminate("../bad", "local", connect=connect)
        self.assertEqual(client.request.call_count, 2)

    def test_upload_rejects_symlinks_hardlinks_and_path_escape(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory).resolve()
            source = base / "item.py"
            source.write_text("pass")
            self.assertEqual(pack.regular(base, "item.py"), source)
            (base / "alias.py").symlink_to(source)
            (base / "copy.py").hardlink_to(source)
            for entry in ["../file", source, "item.py", "alias.py"]:
                with self.assertRaises(ValueError):
                    pack.regular(base, entry)


if __name__ == "__main__":
    unittest.main()
