import unittest

import numpy as np

from gate import results, summary


class GateTests(unittest.TestCase):
    def test_point_estimates_and_repeated_seat_groups_agree_on_balanced_draws(self):
        anchors = [800, 900, 1000]
        records = []
        for opponents in (["3", "3", "3"], ["3", "3", "3"], ["3", "3", "2"], ["3", "2", "1"]):
            seats = ["candidate"] + opponents
            for turn in range(4):
                records.append((len(records), seats[turn:] + seats[:turn], [0, 0, 0, 0]))
        report = results(anchors, records)
        self.assertEqual(report["versus_previous"]["gap"], 0)
        self.assertEqual(report["versus_previous"]["draws"], 36)
        self.assertLess(report["fixed_anchors"]["elo"], 1000)
        self.assertFalse(report["strength_pass"])

    def test_three_comparisons_share_one_game_error(self):
        points = np.array([[3.], [3.], [3.], [0.]])
        counts = np.full_like(points, 3)
        fit = summary(points, counts, np.array([0.]), np.array([[0], [0]]))
        self.assertAlmostEqual(fit["gap"], 190.84850188786498)
        self.assertAlmostEqual(fit["game_se"], 200.592, places=2)


if __name__ == "__main__":
    unittest.main()
