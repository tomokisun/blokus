import argparse
import json
from pathlib import Path

from blocks import block
from pairs import select
from summary import paired


def confirm(root):
    folder = root / "blocks"
    shape = max(json.loads((folder / "batching.json").read_text()), key=lambda r: r["pps"])
    records = []
    for winner in reversed(select(root)):
        mode, workers = winner["mode"], winner["workers"]
        tree = mode != "search"
        for i in range(6):
            order = ("rust", "original") if i % 2 else ("original", "rust")
            for build in order:
                records.append(block(root, f"repeat-{mode}-{i:02d}", mode, workers,
                                     32 if tree else 48, 41000 + i * 100, build=build,
                                     lanes=shape["lanes"] if tree else 48, batch=shape["batch"] if tree else 128,
                                     overlap=tree and shape["overlap"]))
    (folder / "repeat.json").write_text(json.dumps(paired(records, "rust"), indent=2) + "\n")
    earlier = [json.loads((folder / name).read_text()) for name in ["rust-search-profile.json", "tuned-profile.json"]]
    speeds = [row for group in earlier for row in group if not row["profile"]]
    (folder / "combined.json").write_text(json.dumps(paired(speeds + records, "rust"), indent=2) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("root", type=Path)
    args = cli.parse_args()
    confirm(args.root.resolve())
