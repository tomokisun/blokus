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
from targets import examples, training_mode, transfer, visit_counts


def select_device(name):
    if name == "auto":
        name = "cuda" if torch.cuda.is_available() else "mps"
    if name == "cuda":
        if not torch.cuda.is_available() or not torch.cuda.is_bf16_supported():
            raise RuntimeError("A CUDA device with bfloat16 support is required")
    elif not torch.backends.mps.is_available():
        raise RuntimeError("MPS is unavailable")
    return torch.device(name)


def policy_loss(logits, targets, counts):
    if counts is None:
        return F.cross_entropy(logits, targets, reduction="none")
    probabilities = F.log_softmax(logits, dim=1)
    totals = counts.sum(dim=1)
    distribution = -(counts * probabilities).sum(dim=1) / totals.clamp_min(1)
    imitation = -probabilities.gather(1, targets[:, None]).squeeze(1)
    return torch.where(totals > 0, distribution, imitation)


def losses(net, batch, owners=None, counts=None):
    board, context, moves, priors, targets, teachers, valid, margins = batch
    with torch.autocast("cuda", dtype=torch.bfloat16, enabled=board.is_cuda):
        outputs, ownership, _ = net.predictions(board, context)
    outputs = outputs.float()
    logits = policy_logits(outputs, moves, priors)
    weights = valid.float() * (0.55 + 0.45 * ((teachers == 24) | (teachers == 28)).float())
    per_row = policy_loss(logits, targets, counts)
    policy = (per_row * weights).sum() / weights.sum().clamp_min(1)
    estimate = outputs[:, -4:]
    value = F.mse_loss(estimate, margins)
    if owners is not None:
        available = 1 - board[:, :4].sum(dim=1)
        classification = F.cross_entropy(ownership.float(), owners.long(), reduction="none")
        value = value + 0.35 * (classification * available).sum() / available.sum()
    return policy, value, logits, estimate


@torch.no_grad()
def evaluate(net, data, group, batch_size, visits=None):
    net.eval()
    totals = torch.zeros(15, device=data.device)
    for ids in data.groups[group].split(batch_size):
        batch = data.batch(ids)
        _, _, _, _, target, teacher, valid, margin = batch
        _, _, logits, estimate = losses(net, batch)
        expert = valid & ((teacher == 24) | (teacher == 28))
        correct = logits.argmax(dim=1) == target
        totals += torch.stack([
            policy_loss(logits, target, examples(data, ids, visits)).masked_fill(~valid, 0).sum(),
            valid.sum(), (valid & correct).sum(), (valid & (target == 0)).sum(),
            expert.sum(), (expert & correct).sum(),
            (estimate - margin).abs().sum(), ((estimate - margin) ** 2).sum(),
            (estimate * margin).sum(), (estimate ** 2).sum(), (margin ** 2).sum(),
            torch.ones_like(margin).sum(), estimate.sum(), margin.sum(),
            (expert & (target == 0)).sum(),
        ])
    ce, n, ok, base, count, top, mae, squared, xy, x2, y2, seats, sx, sy, top_base = totals.tolist()
    covariance = xy - sx * sy / seats
    deviation = math.sqrt(max(0, x2 - sx * sx / seats) * max(0, y2 - sy * sy / seats))
    if n == 0:
        raise ValueError("No validation policy examples")
    return {
        "policy_nll": ce / n, "agreement": ok / n, "territory": base / n,
        "top_agreement": top / count if count else None,
        "top_territory": top_base / count if count else None,
        "policy_samples": int(n), "expert_samples": int(count),
        "margin_mae": margin_scale * mae / seats,
        "margin_rmse": margin_scale * math.sqrt(squared / seats),
        "zero_rmse": margin_scale * math.sqrt(y2 / seats),
        "correlation": covariance / deviation if deviation else None,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("data", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--owners", type=Path)
    parser.add_argument("--visits", type=Path)
    parser.add_argument("--initial", type=Path)
    parser.add_argument("--device", choices=["auto", "cuda", "mps"], default="auto")
    parser.add_argument("--width", type=int)
    parser.add_argument("--blocks", type=int)
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch", type=int, default=384)
    parser.add_argument("--lr", type=float, default=0.003)
    parser.add_argument("--seed", type=int, default=271226)
    args = parser.parse_args()
    device = select_device(args.device)
    if args.epochs <= 0 or args.batch <= 0:
        parser.error("Epochs and batch size must be positive")
    start = monotonic()
    torch.set_num_threads(2)
    torch.manual_seed(args.seed)
    if device.type == "mps":
        torch.mps.manual_seed(args.seed)
    else:
        torch.cuda.manual_seed_all(args.seed)
    np.random.seed(args.seed)
    rows = records(args.data)
    data = Samples(rows, device)
    visits = visit_counts(args.visits, rows, data)
    owners = None
    if args.owners is not None:
        with args.owners.open("rb") as source:
            if source.read(8) != b"KADOEND1" or args.owners.stat().st_size != 8 + 400 * len(rows):
                raise ValueError("Incompatible ownership labels")
        labels = np.memmap(args.owners, dtype=np.uint8, mode="c", offset=8, shape=(len(rows), 20, 20))
        owners = torch.from_numpy(labels[:data.size]).to(data.device)
    base = torch.load(args.initial, map_location="cpu", weights_only=True) if args.initial else None
    defaults = base["architecture"] if base else dict(width=48, blocks=4)
    architecture = dict(width=args.width or defaults["width"], blocks=args.blocks or defaults["blocks"],
                        ownership=owners is not None)
    model = KadoNet(**architecture)
    if base:
        transfer(model, base, architecture)
    fixed_statistics = bool(base and (base.get("fused_source") or base.get("fixed_statistics")))
    model = model.to(device)
    if device.type == "cuda":
        model = model.to(memory_format=torch.channels_last)
    print("parameters", sum(p.numel() for p in model.parameters()), "device", data.device,
          "bf16", device.type == "cuda", "fixed_statistics", fixed_statistics)
    optimiser = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=0.0002,
                                  fused=True if device.type == "cuda" else None)
    train = data.groups["train"]
    batches = len(train) // args.batch
    if not batches:
        parser.error("A batch must fit in the training split")
    schedule = torch.optim.lr_scheduler.OneCycleLR(
        optimiser, max_lr=args.lr, epochs=args.epochs, steps_per_epoch=batches, pct_start=0.12
    )
    best = math.inf
    for epoch in range(args.epochs):
        training_mode(model, fixed_statistics)
        order = train[torch.randperm(len(train))[:batches * args.batch]]
        totals = torch.zeros(2, device=data.device)
        for i, ids in enumerate(order.split(args.batch)):
            optimiser.zero_grad(set_to_none=True)
            labels = None if owners is None else owners.index_select(0, ids.to(data.device))
            policy, value, _, _ = losses(model, data.batch(ids), labels, examples(data, ids, visits))
            loss = value + 0.25 * policy
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            optimiser.step()
            schedule.step()
            totals += torch.stack([policy, value]).detach()
            if (epoch == 0 and i in (0, 19, 99)) or (i + 1) % 500 == 0:
                print("epoch", epoch + 1, "step", i + 1, "of", batches, "losses",
                      (totals / (i + 1)).tolist(), "seconds", round(monotonic() - start, 2))
        metrics = evaluate(model, data, "validation", args.batch, visits)
        metrics.update(epoch=epoch + 1, elapsed=monotonic() - start)
        print(json.dumps(metrics), flush=True)
        score = (metrics["margin_rmse"] / margin_scale) ** 2 + 0.25 * metrics["policy_nll"]
        if score < best:
            best = score
            pending = args.output.with_suffix(args.output.suffix + ".partial")
            torch.save({"architecture": architecture, "weights": model.state_dict(),
                        "fixed_statistics": fixed_statistics, "metrics": metrics, "seed": args.seed}, pending)
            pending.replace(args.output)
    if not math.isfinite(best):
        raise RuntimeError("Non-finite validation metrics")


if __name__ == "__main__":
    main()
