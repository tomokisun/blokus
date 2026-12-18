import argparse
from collections import defaultdict
import csv
import hashlib
import json
import math
import os
from pathlib import Path
from statistics import mean, median
import subprocess
import tempfile


def timings(samples):
    values = sorted(x / 1e6 for x in samples)
    return dict(n=len(values), mean_ms=mean(values), median_ms=median(values),
                p95_ms=values[math.ceil(len(values) * .95) - 1], max_ms=values[-1])


def measure(exe, output, start, size, seed, device, games):
    if not output.exists():
        pending = Path(tempfile.mkdtemp(dir=output.parent))
        loads = []
        with subprocess.Popen([exe, "decisions", str(start), str(size), str(seed), device, games, pending]) as child:
            while child.poll() is None:
                loads.append(os.getloadavg()[0])
                try:
                    child.wait(timeout=.25)
                except subprocess.TimeoutExpired:
                    pass
        if child.returncode:
            raise RuntimeError(f"Incomplete batch at {pending}")
        (pending / "loads.json").write_text(json.dumps(loads))
        pending.rename(output)
    with (output / "times.csv").open() as stream:
        rows = list(csv.DictReader(stream))
    if len(rows) != size or [int(row["index"]) for row in rows] != list(range(start, start + size)):
        raise ValueError(f"Bad indices in {output}")
    with (output / "decisions.jsonl").open("rb") as file:
        digest = hashlib.sha256(file.read()).hexdigest()
    return digest, rows, json.loads((output / "loads.json").read_text())


def benchmark(original, optimized, games, destination, blocks, size, seed):
    if blocks < 2 or blocks % 2 or size <= 0 or size % 28:
        raise ValueError("Use balanced blocks of all 28 levels")
    samples = defaultdict(list)
    records = []
    launches = [("original", original), ("optimized", optimized)]
    destination.mkdir(parents=True, exist_ok=True)
    for i in range(blocks):
        for device in ["cpu", "default"]:
            order = launches if (i + int(device == "default")) % 2 == 0 else launches[::-1]
            digest = None
            for tag, exe in order:
                path = destination / f"{device}-{i:02d}-{tag}"
                sha, rows, loads = measure(exe, path, i * size, size, seed, device, games)
                if digest is not None and digest != sha:
                    raise ValueError(f"Device output mismatch in {path}")
                digest = sha
                for row in rows:
                    for label, key in [(row["level"], "move_ns"), ("reference", "reference_ns"),
                                       ("territory", "territory_ns")]:
                        samples[tag, device, label].append(int(row[key]))
                records.append(dict(build=tag, device=device, block=i, digest=sha,
                                    min_load=min(loads), max_load=max(loads)))
                print("verified", path.name, sha[:12], flush=True)
    labels = [str(i + 1) for i in range(28)] + ["reference", "territory"]
    summary = {}
    for label in labels:
        row = {}
        for tag, _ in launches:
            row[tag] = {device: timings(samples[tag, device, label]) for device in ["cpu", "default"]}
            row[tag]["combined"] = timings(samples[tag, "cpu", label] + samples[tag, "default", label])
        row["mean_speedup"] = row["original"]["combined"]["mean_ms"] / row["optimized"]["combined"]["mean_ms"]
        for key in ["median_ms", "p95_ms", "max_ms"]:
            row["phone_" + key] = 4 * max(row["optimized"][device][key] for device in ["cpu", "default"])
        summary[label] = row
    result = dict(blocks=blocks, size=size, seed=seed, launches=records, levels=summary)
    (destination / "result.json").write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for arg in ["original", "optimized", "games", "destination"]:
        parser.add_argument(arg, type=Path)
    parser.add_argument("--blocks", type=int, default=10)
    parser.add_argument("--size", type=int, default=840)
    parser.add_argument("--seed", type=int, default=38111)
    benchmark(**vars(parser.parse_args()))
