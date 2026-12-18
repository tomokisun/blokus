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
    values = sorted(wall / 1e6 for wall, _ in samples)
    return dict(n=len(values), mean_ms=mean(values), median_ms=median(values),
                p95_ms=values[math.ceil(len(values) * .95) - 1], max_ms=values[-1],
                cpu_ms=mean(cpu for _, cpu in samples) / 1e6)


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
    digest = hashlib.sha256((output / "decisions.jsonl").read_bytes()).hexdigest()
    return digest, rows, json.loads((output / "loads.json").read_text())


def ratios(pairs):
    values = [p["original"][0] / p["optimized"][0] for p in pairs]
    return dict(median=median(values), low=min(values), high=max(values), values=values)


def collect(rows, samples, matched, tag, device, i):
    totals = defaultdict(lambda: [0, 0])
    for row in rows:
        for label, key in [(row["level"], "move"), ("reference", "reference"),
                           ("territory", "territory")]:
            wall, cpu = int(row[key + "_ns"]), int(row[key + "_cpu"])
            samples[tag, device, label].append((wall, cpu))
            totals[label][0] += wall
            totals[label][1] += cpu
    for key, values in totals.items():
        matched[device, i, key][tag] = values
    return totals


def summarize(samples, matched, blocks):
    labels = [str(i + 1) for i in range(28)] + ["reference", "territory"]
    summary = {}
    for label in labels:
        row = {}
        for tag in ["original", "optimized"]:
            row[tag] = {device: timings(samples[tag, device, label]) for device in ["cpu", "default"]}
            row[tag]["combined"] = timings(samples[tag, "cpu", label] + samples[tag, "default", label])
        for device in ["cpu", "default"]:
            row[device + "_speedup"] = ratios([matched[device, i, label] for i in range(blocks)])
        row["speedup"] = ratios([matched[d, i, label] for i in range(blocks) for d in ["cpu", "default"]])
        for key in ["median_ms", "p95_ms", "max_ms"]:
            row["phone_" + key] = 4 * max(row["optimized"][device][key] for device in ["cpu", "default"])
        summary[label] = row
    return summary


def benchmark(original, optimized, games, destination, blocks, size, seed):
    if blocks < 6 or blocks % 2 or size <= 0 or size % 28:
        raise ValueError("Use at least six balanced blocks of all 28 levels")
    samples = defaultdict(list)
    matched = defaultdict(dict)
    records = []
    launches = [("original", original), ("optimized", optimized)]
    destination.mkdir(parents=True, exist_ok=True)
    inputs = dict(blocks=blocks, size=size, seed=seed)
    for key, path in launches + [("corpus", games)]:
        inputs[key] = hashlib.sha256(path.read_bytes()).hexdigest()
    manifest = destination / "inputs.json"
    if manifest.exists() and inputs != json.loads(manifest.read_text()):
        raise ValueError("Use a fresh directory for different builds or samples")
    manifest.write_text(json.dumps(inputs, indent=2) + "\n")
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
                totals = collect(rows, samples, matched, tag, device, i)
                records.append(dict(build=tag, device=device, block=i, digest=sha, ns=totals,
                                    min_load=min(loads), mean_load=mean(loads), max_load=max(loads)))
                print("verified", path.name, sha[:12], round(mean(loads), 2), flush=True)
    summary = summarize(samples, matched, blocks)
    result = dict(inputs=inputs, launches=records, levels=summary)
    (destination / "result.json").write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for arg in ["original", "optimized", "games", "destination"]:
        parser.add_argument(arg, type=Path)
    parser.add_argument("--blocks", type=int, default=6)
    parser.add_argument("--size", type=int, default=1680)
    parser.add_argument("--seed", type=int, default=38111)
    benchmark(**vars(parser.parse_args()))
