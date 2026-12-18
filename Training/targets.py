from pathlib import Path

import numpy as np
import torch
from torch import nn

from dataset import candidates


def visit_counts(path, rows, samples):
    if path is None:
        return None
    path = Path(path)
    with path.open("rb") as source:
        if source.read(8) != b"KADOVS01" or path.stat().st_size != 8 + 4 * candidates * len(rows):
            raise ValueError("Incompatible root counts")
    counts = np.memmap(path, dtype="<u4", mode="c", offset=8, shape=(len(rows), candidates))
    slots = np.arange(candidates)
    for start in range(0, len(rows), 8192):
        part = slice(start, start + 8192)
        invalid = slots[None, :] >= rows["legal"][part, None]
        if np.any(counts[part][invalid]):
            raise ValueError("Visit on a padded candidate")
    return torch.from_numpy(counts[:samples.size].astype(np.float32)).to(samples.device)


def examples(data, ids, counts):
    if counts is None:
        return None
    return counts.index_select(0, ids.to(data.device))


def transfer(model, checkpoint, architecture):
    base = checkpoint["architecture"]
    if base == architecture:
        model.load_state_dict(checkpoint["weights"])
        return
    if base["ownership"] != architecture["ownership"] or any(
        base[key] > architecture[key] for key in ("width", "blocks")
    ):
        raise ValueError("Warm starts require matching heads and a non-shrinking tower")
    enlarged = model.state_dict()
    for name, source in checkpoint["weights"].items():
        target = enlarged[name]
        if name == "summary.0.weight":
            target.zero_()
            target[:, :base["width"]].copy_(source[:, :base["width"]])
            target[:, architecture["width"]:].copy_(source[:, base["width"]:])
        elif target.shape == source.shape:
            target.copy_(source)
        else:
            target[:source.shape[0]].zero_()
            target[tuple(slice(0, extent) for extent in source.shape)].copy_(source)
    model.load_state_dict(enlarged)


def training_mode(model, fixed_statistics):
    model.train()
    if fixed_statistics:
        for module in model.modules():
            if isinstance(module, nn.BatchNorm2d):
                module.eval()
