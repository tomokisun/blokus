import unittest

import torch

from dataset import policy_size
from refine import symmetries, transform


class SymmetryTests(unittest.TestCase):
    def test_every_board_symmetry_preserves_cell_labels_and_placement_scores(self):
        board = torch.arange(400).reshape(1, 1, 20, 20)
        owners = (board[:, 0] % 5).to(torch.uint8)
        moves = torch.tensor([[[0, 48, 440, 1147, 1208, policy_size]]])
        variants = symmetries(torch.device("cpu"))
        self.assertEqual(len({tuple(cells.tolist()) for cells, _ in variants}), 8)
        for symmetry in variants:
            transformed, labels, indices = transform(board, owners, moves, symmetry)
            torch.testing.assert_close(labels, (transformed[:, 0] % 5).to(torch.uint8))
            for original, shifted in zip(moves.flatten(), indices.flatten()):
                if original >= 1200:
                    self.assertEqual(original.item(), shifted.item())
                else:
                    self.assertEqual((original // 400).item(), (shifted // 400).item())
                    self.assertEqual((original % 400).item(), transformed.flatten()[shifted % 400].item())


if __name__ == "__main__":
    unittest.main()
