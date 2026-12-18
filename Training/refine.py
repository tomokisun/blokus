import argparse
import json
import math
from pathlib import Path
from time import monotonic

import numpy as np
import torch
from torch.nn import functional as F

from dataset import Samples, margin_scale, policy_logits, policy_size, records
from network import load_model


class NeuralGames(Samples):
    def __init__(self, rows, expert, *, testing=False):
        self.expert = expert
        super().__init__(rows, torch.device("mps"), testing=testing)
        rows = rows[-self.size:] if testing else rows[:self.size]
        phase = np.searchsorted([8, 16, 28, 40, 48, 56, 64], rows["ply"], side="right")
        scales = {
            26: [9, 1.45, 0.75, 0.75, 0.87, 0.69, 0.81, 1.47],
            102: [8.64, 0.94, 0.70, 0.77, 0.85, 0.64, 0.64, 1.14],
        }
        scale = np.array(scales[expert], dtype=np.float32)
        self.priors = torch.from_numpy(rows["priors"] * scale[phase, None]).to(self.device)

    def batch(self, indices):
        board, context, moves, priors, targets, levels, valid, margins = super().batch(indices)
        return board, context, moves, priors, targets, levels, valid & (levels >= self.expert - 1), margins


def symmetries(device):
    result = []
    for flip in range(2):
        for turn in range(4):
            board = torch.arange(400).reshape(20, 20).rot90(turn)
            cells = (board.flip(0) if flip else board).flatten()
            maps = torch.cat([cells + i * 400 for i in range(3)] + [torch.arange(1200, policy_size + 1)])
            result.append((cells.to(device), maps.argsort().to(device)))
    return result


def transform(board, labels, moves, symmetry):
    cells, action = symmetry
    board = board.flatten(2).index_select(2, cells).reshape_as(board)
    labels = labels.flatten(1).index_select(1, cells).reshape_as(labels)
    moves = action.index_select(0, moves.flatten().long()).reshape_as(moves)
    return board, labels, moves


def objective(net, batch, labels, symmetry, expert):
    board, context, moves, priors, targets, teachers, valid, margins = batch
    if symmetry is not None:
        board, labels, moves = transform(board, labels, moves, symmetry)
    outputs, ownership, _ = net.predictions(board, context)
    weights = valid.float() * (0.7 + 0.3 * (teachers == expert).float())
    policy = F.cross_entropy(policy_logits(outputs, moves, priors), targets, reduction="none")
    policy = (policy * weights).sum() / weights.sum().clamp_min(1)
    value = F.smooth_l1_loss(outputs[:, -4:].contiguous(), margins, beta=0.5)
    available = 1 - board[:, :4].sum(dim=1)
    errors = F.cross_entropy(ownership, labels.long(), reduction="none")
    ownership = (errors * available).sum() / available.sum()
    return value + 0.35 * ownership + 0.2 * policy


@torch.no_grad()
def evaluate(net, data, group, batch_size):
    net.eval()
    totals = torch.zeros(9, device=data.device)
    for ids in data.groups[group].split(batch_size):
        board, context, moves, priors, targets, teachers, valid, margins = data.batch(ids)
        outputs, _, _ = net.predictions(board, context)
        logits = policy_logits(outputs, moves, priors)
        errors = outputs[:, -4:] - margins
        selected = valid & (teachers == data.expert)
        best = logits.gather(1, targets[:, None])
        hits = (logits > best).sum(dim=1) < 4
        totals += torch.stack([
            selected.sum(), (selected & (targets == 0)).sum(),
            (selected & (logits.argmax(dim=1) == targets)).sum(),
            (selected & (targets < 4)).sum(), (selected & hits).sum(),
            F.cross_entropy(logits, targets, reduction="none").masked_fill(~selected, 0).sum(),
            errors.abs().sum(), errors.square().sum(), torch.ones_like(errors).sum(),
        ])
    n, prior, policy, prior4, policy4, ce, mae, mse, seats = totals.tolist()
    if n == 0:
        raise ValueError("Each split needs decisions by the requested teacher")
    return {
        "positions": int(seats / 4), "expert": int(n), "prior": prior / n,
        "policy": policy / n, "prior4": prior4 / n, "policy4": policy4 / n,
        "nll": ce / n, "mae": margin_scale * mae / seats,
        "rmse": margin_scale * math.sqrt(mse / seats),
    }


def run(args):
    start = monotonic()
    torch.set_num_threads(2)
    torch.manual_seed(args.seed)
    torch.mps.manual_seed(args.seed)
    order = np.random.default_rng(args.seed)
    rows = records(args.data)
    train = NeuralGames(rows, args.expert)
    owners = args.owners
    with owners.open("rb") as source:
        if source.read(8) != b"KADOEND1" or owners.stat().st_size != 8 + len(rows) * 400:
            raise ValueError("Invalid final ownership data")
    labels = np.memmap(owners, dtype=np.uint8, mode="c", offset=8, shape=(len(rows), 20, 20))
    labels = torch.from_numpy(labels[:train.size]).to(train.device)
    model = load_model(args.base).to(train.device)
    architecture = torch.load(args.base, map_location="cpu", weights_only=True)["architecture"]
    optimiser = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=0.0002)
    indices = train.groups["train"]
    batches = len(indices) // args.batch
    schedule = torch.optim.lr_scheduler.OneCycleLR(
        optimiser, max_lr=args.lr, epochs=args.epochs, steps_per_epoch=batches, pct_start=0.18
    )
    transformations = symmetries(train.device)
    best = math.inf
    for epoch in range(args.epochs + 1):
        if epoch:
            model.train()
            games = indices[torch.randperm(len(indices))[:batches * args.batch]]
            for batch in games.split(args.batch):
                optimiser.zero_grad(set_to_none=True)
                end = labels.index_select(0, batch.to(train.device))
                symmetry = transformations[order.integers(1, 8)] if order.random() < 0.6 else None
                loss = objective(model, train.batch(batch), end, symmetry, args.expert)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 2)
                optimiser.step()
                schedule.step()
        report = evaluate(model, train, "validation", args.batch)
        report.update(epoch=epoch, seconds=monotonic() - start)
        print(json.dumps(report), flush=True)
        score = (report["rmse"] / margin_scale) ** 2 + 0.2 * report["nll"]
        if score < best:
            best = score
            torch.save({"architecture": architecture, "weights": model.state_dict(),
                        "metrics": report, "seed": args.seed}, args.output)
    if not math.isfinite(best):
        raise ValueError("No finite checkpoint")
    test = NeuralGames(rows, args.expert, testing=True)
    final = load_model(args.output).to(test.device)
    print(json.dumps({"test": evaluate(final, test, "test", args.batch)}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("base", type=Path)
    parser.add_argument("data", type=Path)
    parser.add_argument("owners", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--batch", type=int, default=512)
    parser.add_argument("--epochs", type=int, default=12)
    parser.add_argument("--lr", type=float, default=0.001)
    parser.add_argument("--seed", type=int, default=271112)
    parser.add_argument("--expert", type=int, choices=[26, 102], default=26)
    run(parser.parse_args())
