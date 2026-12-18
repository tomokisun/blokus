from pathlib import Path

import numpy as np
import torch

planes = 24
context_size = 208
candidates = 32
indices_per_move = 28
policy_size = 1221
margin_scale = 12.0
prior_weights = np.array([
    [9.0, 9.0, 1.0, 0.9, 0.7, 0.9, 1.5],
    [9.0, 1.0, 0.9, 0.9, 0.6, 0.9, 1.5],
], dtype=np.float32)
phase_ends = np.array([16, 28, 40, 48, 56, 64])
record = np.dtype([
    ("game", "<u4"),
    ("ply", "u1"),
    ("teacher", "u1"),
    ("choice", "u1"),
    ("legal", "u1"),
    ("scores", "i1", (4,)),
    ("cells", "<u4", (400,)),
    ("context", "<f4", (context_size,)),
    ("moves", "<u2", (candidates, indices_per_move)),
    ("priors", "<f4", (candidates,)),
])


def records(path):
    path = Path(path)
    with path.open("rb") as source:
        if source.read(8) != b"KADOPV01" or (path.stat().st_size - 8) % record.itemsize:
            raise ValueError("Unexpected Kado training data format")
    return np.memmap(path, dtype=record, mode="r", offset=8)


def partition(games):
    count = int(games.max()) + 1
    held_out = max(4, count // 16)
    return {"train": games < count - 2 * held_out,
            "validation": (games >= count - 2 * held_out) & (games < count - held_out),
            "test": games >= count - held_out}


def unpack(cells):
    shifts = np.arange(planes, dtype=np.uint32)[None, :, None]
    bits = (cells[:, None, :] >> shifts) & 1
    return torch.from_numpy(bits.astype(np.float32)).reshape(-1, planes, 20, 20)


def policy_logits(predictions, moves, priors):
    maps = torch.nn.functional.pad(predictions[:, :policy_size], (0, 1))
    points = maps.gather(1, moves.flatten(1).long()).reshape_as(moves)
    return points.sum(dim=2) + priors


class Samples:
    def __init__(self, rows, device, *, testing=False):
        self.device = device
        groups = partition(rows["game"])
        first_test = int(np.flatnonzero(groups["test"])[0])
        selection = slice(first_test, None) if testing else slice(None, first_test)
        rows = rows[selection]
        self.size = len(rows)
        self.groups = {}
        for name, group in groups.items():
            mask = group[selection]
            if not mask.any():
                continue
            self.groups[name] = torch.from_numpy(np.flatnonzero(mask))
            print(name, "games", len(np.unique(rows["game"][mask])), "positions", int(mask.sum()))

        def tensor(field, dtype):
            return torch.from_numpy(np.ascontiguousarray(rows[field], dtype=dtype)).to(device)

        self.cells = tensor("cells", np.int32)
        self.shifts = torch.arange(planes, dtype=torch.int32, device=device).view(1, -1, 1)
        self.context = tensor("context", np.float32)
        self.moves = tensor("moves", np.int16)
        phase = np.searchsorted(phase_ends, rows["ply"], side="right")
        scales = prior_weights[(rows["teacher"] == 24).astype(np.int32), phase]
        guided = rows["teacher"] == 28
        if guided.any():
            limits = [8, 16, 28, 40, 48, 64]
            schedule = np.array([8.64, 0.94, 0.70, 0.77, 0.85, 0.64, 1.14], dtype=np.float32)
            scales[guided] = schedule[np.searchsorted(limits, rows["ply"][guided], side="right")]
        self.priors = tensor("priors", np.float32) * torch.from_numpy(scales).to(device)[:, None]
        self.choices = tensor("choice", np.int32)
        self.teachers = tensor("teacher", np.int32)
        self.legal = tensor("legal", np.int32)
        self.scores = tensor("scores", np.float32)

    def batch(self, indices):
        index = indices.to(self.device)
        packed = self.cells.index_select(0, index)
        board = ((packed.unsqueeze(1) >> self.shifts) & 1).float().view(-1, planes, 20, 20)
        context = self.context.index_select(0, index)
        moves = self.moves.index_select(0, index)
        priors = self.priors.index_select(0, index)
        targets = self.choices.index_select(0, index).long()
        teachers = self.teachers.index_select(0, index)
        valid = (targets < candidates) & (self.legal.index_select(0, index) > 1) & (teachers >= 23)
        scores = self.scores.index_select(0, index)
        margins = (scores - scores.mean(dim=1, keepdim=True)) / margin_scale
        return board, context, moves, priors, targets.clamp_max(candidates - 1), teachers, valid, margins
