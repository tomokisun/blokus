import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import restore_weights

from summary import compare, matching, phase_table


def blocks():
    records = []
    for i in range(6):
        pair = [dict(build=build, profile=False, workers=4, games=12, seed=i, mode="cpu", load=[20, 30, 55],
                     digest=str(i), positions=850, cpu_s=3., wall_s=wall, pps=850 / wall, samples=10, gpu_pct=25)
                for build, wall in [("original", 2), ("rust", 4 if i == 0 else 1)]]
        records.extend(pair[::-1] if i % 2 else pair)
    return records


class SampleIntegrity(unittest.TestCase):
    def test_queue_time_is_reported_inside_inference_only(self):
        result = phase_table([1000, 2000, 3000, 0, 4000, 0], 1000, 2)
        self.assertEqual(result["share_pct"]["inference"], 40)
        self.assertEqual(result["share_pct"]["queue_subset"], 10)
        self.assertEqual(result["us_per_decision"]["inference"], 2)
        with self.assertRaises(ValueError):
            phase_table([0, 0, 0, 0, 1000, 0], 1001, 1)

    def test_busy_pairs_count_and_the_range_includes_a_slow_block(self):
        data = compare(blocks(), "rust")
        self.assertEqual(data["speedup"], dict(low=0.5, high=2, median=2))
        self.assertEqual(data["candidate"]["load"], [20, 30, 55])
        self.assertEqual(data["baseline"]["cpu_s"], 18)

    def test_different_workers_duplicate_seeds_and_wrong_order_are_rejected(self):
        rows = blocks()
        with self.assertRaises(ValueError):
            compare(rows[:8], "rust")
        with self.assertRaises(ValueError):
            compare(rows[:2] + rows[2:4][::-1] + rows[4:], "rust")
        with self.assertRaises(ValueError):
            compare(rows + rows[:2], "rust")
        with self.assertRaisesRegex(ValueError, "workers"):
            matching(rows[0], {**rows[1], "workers": 1})

    def test_instrumentation_cannot_change_the_record(self):
        row = blocks()[0]
        with self.assertRaisesRegex(ValueError, "Signposts"):
            matching(row, {**row, "profile": True, "digest": "different"})


class HistoricalInputs(unittest.TestCase):
    def test_failed_validation_never_leaves_an_apparent_parent_checkpoint(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            parent = root / "historical/first"
            parent.mkdir(parents=True)
            for name in ["positions.bin", "owners.bin"]:
                (parent / name).write_bytes(b"input")
            (root / "Results").mkdir()
            expected = {name: restore_weights.digest(parent / name) for name in ["positions.bin", "owners.bin"]}
            (root / "Results/training.json").write_text(json.dumps(dict(dataset_sha256=expected)))

            def failed(history, source, phase, output, report):
                output.write_bytes(b"invalid")
                raise ValueError("different validation")

            with patch.object(restore_weights, "training", root), patch.object(restore_weights, "archive"), \
                    patch.object(restore_weights, "reconstruct", side_effect=failed):
                with self.assertRaisesRegex(ValueError, "different validation"):
                    restore_weights.restore(root, "first")
            self.assertEqual(sorted(item.name for item in parent.iterdir()), ["owners.bin", "positions.bin"])


if __name__ == "__main__":
    unittest.main()
