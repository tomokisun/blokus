import json
from pathlib import Path
import tempfile
import unittest

from summary import phase_table, swift


class SampleIntegrity(unittest.TestCase):
    def test_queue_time_is_reported_inside_inference_only(self):
        result = phase_table([1000, 2000, 3000, 0, 4000, 0], 1000, 2)
        self.assertEqual(result["share_pct"]["inference"], 40)
        self.assertEqual(result["share_pct"]["queue_subset"], 10)
        self.assertEqual(result["us_per_decision"]["inference"], 2)
        with self.assertRaises(ValueError):
            phase_table([0, 0, 0, 0, 1000, 0], 1001, 1)

    def test_high_load_and_changed_decisions_disqualify_the_comparison(self):
        with tempfile.TemporaryDirectory() as parent:
            folder = Path(parent) / "bench-original"
            folder.mkdir()
            for mode in ["search", "cpu", "default"]:
                workers = [1, 2, 3, 4, 6, 8, 12] if mode == "search" else [1, 2, 3, 4]
                payload = dict(load=[3.9], gpu=[10], positions=50, games=1, phase_ns=[0] * 7)
                for count in workers:
                    sample = dict(**payload, workers=count, pps=count)
                    (folder / f"original-{mode}-{count}-1-38101.json").write_text(json.dumps(sample))
                for tag in ["original", "original-meter"]:
                    path = folder / f"{tag}-{mode}-{workers[-1]}-1-38102"
                    if tag.endswith("meter"):
                        sample["phase_ns"] = [1, 2, 3, 4, 5, 2, 16]
                    path.with_suffix(".json").write_text(json.dumps(sample))
                    path.with_suffix(".resume").write_text('[{"recorded": {"moves": [1, 2]}}]')
            self.assertEqual(swift(folder)["selected"]["search"]["workers"], 12)
            row = folder / "original-search-4-1-38101.json"
            original = row.read_text()
            row.write_text(original.replace("3.9", "4.0"))
            with self.assertRaisesRegex(ValueError, "load"):
                swift(folder)
            row.write_text(original)
            (folder / "original-meter-search-12-1-38102.resume").write_text('[{"recorded": {"moves": [1]}}]')
            with self.assertRaisesRegex(ValueError, "Signposts"):
                swift(folder)


if __name__ == "__main__":
    unittest.main()
