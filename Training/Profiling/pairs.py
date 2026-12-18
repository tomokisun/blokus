import argparse
import json
from pathlib import Path

from blocks import block


def select(root):
    sweeps = json.loads((root / "blocks/sweep.json").read_text())
    best = {mode: max(attempts, key=lambda x: x["pps"]) for mode, attempts in sweeps.items()}
    tree = max([best["cpu"], best["default"]], key=lambda x: x["pps"])
    return [best["search"], tree]


def compare(root, candidate, pairs, *, stages, search_only=False):
    if pairs < 5:
        raise ValueError("At least five paired blocks are required")
    outputs = []
    for choice in select(root):
        mode = choice["mode"]
        search = mode == "search"
        if search_only and not search:
            continue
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
    suffix = ("-search" if search_only else "") + ("-profile" if stages else "")
    (root / f"blocks/{candidate}{suffix}.json").write_text(json.dumps(outputs, indent=2) + "\n")


def scale(root):
    results = []
    for workers in [1, 2, 3, 4, 6, 8, 12]:
        results.append(block(root, f"scale-search-{workers}", "search", workers, 24, 38101,
                             build="rust", lanes=24, batch=128))
    widths = json.loads((root / "blocks/batching.json").read_text())
    best = max(widths, key=lambda row: row["pps"])
    sizes = [1, 2, 4, 6, 8, 10] if best["overlap"] else [1, 2, 4, 6, 8, 10, 12]
    for workers in sizes:
        results.append(block(root, f"scale-mixed-{workers}", "mixed", workers, 32, 38101,
                             build="rust", lanes=best["lanes"], batch=best["batch"], overlap=best["overlap"]))
    plan = json.loads((Path(__file__).resolve().parents[1] / "RunPod/plan.json").read_text())
    results.append(block(root, "forecast", "selfplay", plan["workers"], 64, 38104, build="rust",
                         lanes=plan["inflight"], batch=plan["batch"], encode=True))
    (root / "blocks/scale.json").write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("root", type=Path)
    cli.add_argument("candidate", choices=["rust", "optimized", "scale"])
    cli.add_argument("--pairs", type=int, default=6)
    cli.add_argument("--stages", action="store_true")
    cli.add_argument("--search-only", action="store_true")
    args = cli.parse_args()
    if args.candidate == "scale":
        scale(args.root.resolve())
    else:
        compare(args.root.resolve(), args.candidate, args.pairs, stages=args.stages, search_only=args.search_only)
