import argparse
import json
from pathlib import Path

from blocks import block
from pairs import select


def tune(root):
    workers = select(root)[1]["workers"]
    rows = []
    for lanes, overlap in [(16, False), (8, True), (32, False), (16, True)]:
        label = f"shape-{lanes}-{int(overlap)}"
        rows.append(block(root, label, "mixed", workers, 32, 38400, build="rust",
                          lanes=lanes, batch=8 * lanes, overlap=overlap))
    (root / "blocks/batching.json").write_text(json.dumps(rows, indent=2) + "\n")


def compare(root):
    choice = select(root)[1]
    options = json.loads((root / "blocks/batching.json").read_text())
    best = max(options, key=lambda row: row["pps"])
    mode = choice["mode"]
    workers = choice["workers"]
    results = []
    for index in range(6):
        seed = 39000 + index * 100
        label = f"tuned-{index:02d}"
        order = ["original", "rust"] if index % 2 == 0 else ["rust", "original"]
        for profile in (False, True):
            for build in reversed(order) if profile else order:
                row = block(root, label, mode, workers, 32, seed, build=build, profile=profile,
                            lanes=best["lanes"], batch=best["batch"], overlap=best["overlap"])
                results.append(row)
    (root / "blocks/tuned-profile.json").write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("root", type=Path)
    cli.add_argument("operation", choices=["tune", "compare"])
    args = cli.parse_args()
    action = tune if args.operation == "tune" else compare
    action(args.root.resolve())
