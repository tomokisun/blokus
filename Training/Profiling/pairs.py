import argparse
import json
from pathlib import Path

from blocks import block


def select(root):
    sweeps = json.loads((root / "blocks/sweep.json").read_text())
    best = {mode: max(attempts, key=lambda x: x["pps"]) for mode, attempts in sweeps.items()}
    tree = max([best["cpu"], best["default"]], key=lambda x: x["pps"])
    return [best["search"], tree]


def compare(root, candidate, pairs, *, stages):
    if pairs < 5:
        raise ValueError("At least five paired blocks are required")
    outputs = []
    for choice in select(root):
        mode = choice["mode"]
        search = mode == "search"
        workers = choice["workers"]
        games = 48 if search else 12
        for i in range(pairs):
            label = f"{candidate}-{mode}-{i:02d}"
            seed = 38200 + 100 * i
            order = ["original", candidate]
            if i % 2:
                order.reverse()
            for build in order:
                outputs.append(block(root, label, mode, workers, games, seed, build=build,
                                     lanes=games, batch=128))
            if stages:
                for build in reversed(order):
                    outputs.append(block(root, label, mode, workers, games, seed, build=build,
                                         lanes=games, batch=128, profile=True))
    suffix = "-profile" if stages else ""
    (root / f"blocks/{candidate}{suffix}.json").write_text(json.dumps(outputs, indent=2) + "\n")


def scale(root):
    results = []
    for mode in ["search", "mixed"]:
        for workers in ([1, 2, 3, 4, 6, 8, 12] if mode == "search" else [1, 2, 4, 8, 12]):
            count = 24 if mode == "search" else 12
            results.append(block(root, f"scale-{mode}-{workers}", mode, workers, count, 38101,
                                 build="rust", lanes=count, batch=128))
    for lanes, batch, overlap in [(12, 128, False), (24, 256, False), (12, 128, True)]:
        tag = f"width-{lanes}-{batch}-{int(overlap)}"
        results.append(block(root, tag, "mixed", 4, 24, 38103, build="rust", lanes=lanes,
                             batch=batch, overlap=overlap))
    results.append(block(root, "forecast", "selfplay", 10, 64, 38104, build="rust", lanes=64,
                         batch=256, encode=True))
    (root / "blocks/scale.json").write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("root", type=Path)
    cli.add_argument("candidate", choices=["rust", "optimized", "scale"])
    cli.add_argument("--pairs", type=int, default=6)
    cli.add_argument("--stages", action="store_true")
    args = cli.parse_args()
    if args.candidate == "scale":
        scale(args.root.resolve())
    else:
        compare(args.root.resolve(), args.candidate, args.pairs, stages=args.stages)
