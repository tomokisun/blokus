import argparse
import json
import math
from pathlib import Path
from time import monotonic

import numpy as np
import torch
from torch.nn import functional as F

from dataset import Samples, margin_scale, policy_logits, records
from network import KadoNet


def losses(net, batch, owners=None):
    board, context, moves, priors, targets, teachers, valid, margins = batch
    outputs, ownership, _ = net.predictions(board, context)
    logits = policy_logits(outputs, moves, priors)
    weights = valid.float() * (0.55 + 0.45 * (teachers == 24).float())
    per_row = F.cross_entropy(logits, targets, reduction="none")
    policy = (per_row * weights).sum() / weights.sum().clamp_min(1)
    estimate = outputs[:, -4:]
    value = F.mse_loss(estimate, margins)
    if owners is not None:
        available = 1 - board[:, :4].sum(dim=1)
        classification = F.cross_entropy(ownership, owners.long(), reduction="none")
        value = value + 0.35 * (classification * available).sum() / available.sum()
    return policy, value, logits, estimate


@torch.no_grad()
def evaluate(net, data, group, batch_size):
    net.eval()
    totals = torch.zeros(15, device=data.device)
    for ids in data.groups[group].split(batch_size):
        batch = data.batch(ids)
        _, _, _, _, target, teacher, valid, margin = batch
        _, _, logits, estimate = losses(net, batch)
        expert = valid & (teacher == 24)
        correct = logits.argmax(dim=1) == target
        totals += torch.stack([
            F.cross_entropy(logits, target, reduction="none").masked_fill(~valid, 0).sum(),
            valid.sum(), (valid & correct).sum(), (valid & (target == 0)).sum(),
            expert.sum(), (expert & correct).sum(),
            (estimate - margin).abs().sum(), ((estimate - margin) ** 2).sum(),
            (estimate * margin).sum(), (estimate ** 2).sum(), (margin ** 2).sum(),
            torch.ones_like(margin).sum(), estimate.sum(), margin.sum(),
            (expert & (target == 0)).sum(),
        ])
    ce, n, ok, base, count, top, mae, squared, xy, x2, y2, seats, sx, sy, top_base = totals.tolist()
    covariance = xy - sx * sy / seats
    deviation = math.sqrt((x2 - sx * sx / seats) * (y2 - sy * sy / seats))
    return {
        "policy_nll": ce / n, "agreement": ok / n, "territory": base / n,
        "top_agreement": top / count, "top_territory": top_base / count,
        "policy_samples": int(n), "expert_samples": int(count),
        "margin_mae": margin_scale * mae / seats,
        "margin_rmse": margin_scale * math.sqrt(squared / seats),
        "zero_rmse": margin_scale * math.sqrt(y2 / seats),
        "correlation": covariance / deviation,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("data", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--owners", type=Path)
    parser.add_argument("--width", type=int, default=48)
    parser.add_argument("--blocks", type=int, default=4)
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch", type=int, default=384)
    parser.add_argument("--lr", type=float, default=0.003)
    parser.add_argument("--seed", type=int, default=271226)
    args = parser.parse_args()
    if not torch.backends.mps.is_available():
        raise RuntimeError("MPS is required for training")
    start = monotonic()
    torch.set_num_threads(2)
    torch.manual_seed(args.seed)
    torch.mps.manual_seed(args.seed)
    np.random.seed(args.seed)
    rows = records(args.data)
    data = Samples(rows, torch.device("mps"))
    owners = None
    if args.owners is not None:
        with args.owners.open("rb") as source:
            if source.read(8) != b"KADOEND1" or args.owners.stat().st_size != 8 + 400 * len(rows):
                raise ValueError("Incompatible ownership labels")
        labels = np.memmap(args.owners, dtype=np.uint8, mode="c", offset=8, shape=(len(rows), 20, 20))
        owners = torch.from_numpy(labels[:data.size]).to(data.device)
    architecture = {"width": args.width, "blocks": args.blocks, "ownership": owners is not None}
    model = KadoNet(**architecture).to(data.device)
    print("parameters", sum(p.numel() for p in model.parameters()), "device", data.device)
    optimiser = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=0.0002)
    train = data.groups["train"]
    batches = len(train) // args.batch
    schedule = torch.optim.lr_scheduler.OneCycleLR(
        optimiser, max_lr=args.lr, epochs=args.epochs, steps_per_epoch=batches, pct_start=0.12
    )
    best = math.inf
    for epoch in range(args.epochs):
        model.train()
        order = train[torch.randperm(len(train))[:batches * args.batch]]
        totals = torch.zeros(2, device=data.device)
        for i, ids in enumerate(order.split(args.batch)):
            optimiser.zero_grad(set_to_none=True)
            labels = None if owners is None else owners.index_select(0, ids.to(data.device))
            policy, value, _, _ = losses(model, data.batch(ids), labels)
            loss = value + 0.25 * policy
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            optimiser.step()
            schedule.step()
            totals += torch.stack([policy, value]).detach()
            if (epoch == 0 and i in (0, 19, 99)) or (i + 1) % 500 == 0:
                print("epoch", epoch + 1, "step", i + 1, "of", batches, "losses",
                      (totals / (i + 1)).tolist(), "seconds", round(monotonic() - start, 2))
        metrics = evaluate(model, data, "validation", args.batch)
        metrics.update(epoch=epoch + 1, elapsed=monotonic() - start)
        print(json.dumps(metrics), flush=True)
        score = (metrics["margin_rmse"] / margin_scale) ** 2 + 0.25 * metrics["policy_nll"]
        if score < best:
            best = score
            torch.save({"architecture": architecture, "weights": model.state_dict(),
                        "metrics": metrics, "seed": args.seed}, args.output)
    if not math.isfinite(best):
        raise RuntimeError("Non-finite validation metrics")


if __name__ == "__main__":
    main()
