import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
from statistics import mean
import subprocess
import sys
import tempfile
import time


training = Path(__file__).resolve().parents[1]


def utilization():
    raw = subprocess.check_output(["ioreg", "-a", "-r", "-c", "IOAccelerator"])
    return max(item["PerformanceStatistics"]["Device Utilization %"]
               for item in plistlib.loads(raw) if "PerformanceStatistics" in item)


def measured(command, output):
    samples = []
    with (output / "stdout").open("wb") as out, (output / "stderr").open("wb") as err:
        with subprocess.Popen(command, stdout=out, stderr=err) as process:
            while process.poll() is None:
                samples.append((time.time_ns(), os.getloadavg()[0], utilization()))
                try:
                    process.wait(timeout=.18)
                except subprocess.TimeoutExpired:
                    pass
        if process.returncode:
            raise RuntimeError(f"Failed command, see {output / 'stderr'}")
    (output / "samples.json").write_text(json.dumps(samples))
    return samples


def series(samples, start, elapsed):
    points = [(load, gpu) for moment, load, gpu in samples if start <= moment <= start + elapsed]
    if not points:
        raise ValueError("Missing load samples")
    loads, gpu = zip(*points)
    return dict(load=[min(loads), mean(loads), max(loads)], gpu_pct=mean(gpu), samples=len(points),
                utc=datetime.fromtimestamp(start / 1e9, timezone.utc).isoformat(timespec="seconds"))


def block(root, label, mode, workers, games, seed, *, build="original", profile=False,
          lanes=32, batch=256, overlap=False, encode=False):
    directory = root / "blocks"
    directory.mkdir(exist_ok=True)
    tag = label + "-" + build + ("-meter" if profile else "")
    final = directory / tag
    if final.exists():
        prior = json.loads((final / "block.json").read_text())
        if (prior["workers"], prior["games"], prior["seed"], prior["mode"]) != (workers, games, seed, mode):
            raise ValueError("Incompatible saved block")
        return prior
    output = Path(tempfile.mkdtemp(prefix=tag + ".partial-", dir=directory))
    data = dict(mode=mode, workers=workers, games=games, seed=seed, build=build, profile=profile)
    if build == "rust":
        kind = {"search": "search", "selfplay": "selfplay"}.get(mode, "mixed")
        paths = [root / "checkpoints" / f"level{n}.pt" for n in [27, 28]]
        models = {"search": [], "mixed": paths, "selfplay": paths[1:]}[kind]
        command = [sys.executable, training / "engine.py", kind, output, *models, "--games", str(games),
                   "--seed", str(seed), "--workers", str(workers), "--inflight", str(lanes),
                   "--batch", str(batch), "--device", "mps"]
        if profile:
            command.extend(["--library", root / "libmeter.dylib"])
        if overlap:
            command.append("--overlap")
        if encode:
            command.append("--encode")
        samples = measured(command, output)
        raw = json.loads((output / "metrics.json").read_text())
        positions, wall, cpu = raw["decisions"], raw["wall_ns"], raw["cpu_ns"]
        data.update(series(samples, raw["start_epoch_ns"], raw["total_ns"]))
        data.update(lanes=lanes, batch=batch, overlap=overlap, export_ns=raw["export_ns"],
                    callback_ns=raw["inference_ns"], evaluated=raw["evaluated"], batches=raw["batches"],
                    phase_ns=raw["phase_ns"], queued_ns=raw["queue_ns"], total_ns=raw["total_ns"])
        with (output / "teachers.jsonl").open() as stream:
            moves = [json.loads(line)["record"]["moves"] for line in stream]
    else:
        exe = root / "profiling" / (build + ("-meter" if profile else "")) / ".build/release/KadoTraining"
        command = [exe, "pace", mode, str(workers), str(games), str(seed)]
        samples = measured(command, output)
        raw = json.loads((output / "stdout").read_text())
        positions, wall, cpu = raw["decisions"], raw["wall"], raw["cpu"]
        data.update(series(samples, raw["start"], wall))
        costs = [sum(game["work"][i] for game in raw["stream"]) for i in range(7)]
        data.update(phase_ns=costs[:5] + [costs[6] - sum(costs[:5])], queued_ns=costs[5])
        moves = [item["recorded"]["moves"] for item in raw["stream"]]
    if len(moves) != games or sum(map(len, moves)) != positions:
        raise ValueError("Incomplete games")
    fingerprint = json.dumps(moves, sort_keys=True, separators=(",", ":")).encode()
    data.update(digest=hashlib.sha256(fingerprint).hexdigest(), positions=positions, wall_s=wall / 1e9,
                cpu_s=cpu / 1e9, cpu_pct=100 * cpu / data.get("total_ns", wall),
                pps=positions * 1e9 / wall, games_hour=games * 3.6e12 / wall)
    (output / "block.json").write_text(json.dumps(data, indent=2) + "\n")
    output.rename(final)
    print(tag, round(data["pps"], 2), round(data["cpu_s"], 2), round(data["load"][1], 2), flush=True)
    return data


def sweep(root):
    results = {}
    for mode in ["search", "cpu", "default"]:
        sizes = [1, 2, 3, 4, 6, 8, 12] if mode == "search" else [1, 2, 3, 4]
        count = 24 if mode == "search" else 12
        attempts = [block(root, f"sweep-{mode}-{size}", mode, size, count, 38101) for size in sizes]
        best = max(attempts, key=lambda row: row["pps"])
        results[mode] = attempts
        for metered in [False, True]:
            block(root, f"confirm-{mode}", mode, best["workers"], count, 38102, profile=metered)
    (root / "blocks/sweep.json").write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("root", type=Path)
    args = cli.parse_args()
    sweep(args.root.resolve())
