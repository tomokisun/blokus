import argparse
import datetime
import json
import os
from pathlib import Path
import plistlib
import subprocess
import time


def stamp():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds")


def utilization():
    raw = subprocess.check_output(["ioreg", "-a", "-r", "-c", "IOAccelerator"])
    return max(item["PerformanceStatistics"]["Device Utilization %"]
               for item in plistlib.loads(raw) if "PerformanceStatistics" in item)


def log(path, line):
    with path.open("a") as output:
        output.write(json.dumps(line, separators=(",", ":")) + "\n")


def run(work, command, label):
    while True:
        load = os.getloadavg()[0]
        if load < 4 and not (work / "hold").exists():
            break
        log(work / "waiting.jsonl", [stamp(), load, label])
        time.sleep(4)
    with (work / "last.stdout").open("wb") as out, (work / "last.stderr").open("wb") as err:
        if os.getloadavg()[0] >= 4:
            return None
        child = subprocess.Popen(command, stdout=out, stderr=err)
        samples = []
        gpu = []
        next_gpu = 0
        try:
            while True:
                current = os.getloadavg()[0]
                samples.append([stamp(), current])
                if current >= 4 or (work / "hold").exists():
                    child.kill()
                    child.wait()
                    log(work / "interrupted.jsonl", [label, samples])
                    return None
                if child.poll() is not None:
                    break
                if time.monotonic() >= next_gpu:
                    gpu.append([stamp(), utilization()])
                    next_gpu = time.monotonic() + .25
                time.sleep(.05)
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()
        if child.returncode:
            raise RuntimeError((work / "last.stderr").read_text()[:1800])
        log(work / "samples.jsonl", [label, samples, gpu])
        return {"load": [r[1] for r in samples], "gpu": [r[1] for r in gpu]}


def trial(root, work, build, kind, workers, games, seed):
    label = f"{build}-{kind}-{workers}-{games}-{seed}"
    cache = work / (label + ".json")
    if cache.exists():
        return json.loads(cache.read_text())
    resume = work / (label + ".resume")
    state = work / (label + ".partial")
    exe = root / build / ".build/release/KadoTraining"
    while not exe.exists():
        time.sleep(1)
    record = {"kind": kind, "workers": workers, "games": games, "seed": seed, "positions": 0,
              "wall": 0, "cpu": 0, "load": [], "gpu": [], "chunks": 0}
    if state.exists():
        record = json.loads(state.read_text())
    step = 84
    while True:
        cmd = list(map(str, [exe, "pace", kind, workers, games, seed, step, resume]))
        sample = run(work, cmd, label)
        if sample is None:
            step = max(1, step // 2)
            continue
        raw = json.loads((work / "last.stdout").read_bytes())
        if raw["decisions"] == 0:
            break
        for field in ("load", "gpu"):
            record[field] += sample[field]
        record["positions"] += raw["decisions"]
        record["wall"] += raw["wall"]
        record["cpu"] += raw["cpu"]
        record["chunks"] += 1
        resume.write_text(json.dumps(raw["stream"]))
        state.write_text(json.dumps(record))
        if step == 84:
            break
    games_data = json.loads(resume.read_text())
    assert record["positions"] == sum(len(item["recorded"]["moves"]) for item in games_data)
    record["phase_ns"] = [sum(d["work"][i] for d in games_data) for i in range(7)]
    record["seconds"] = record["wall"] / 1e9
    record["pps"] = record["positions"] / record["seconds"]
    record["games_hour"] = games * 3600 / record["seconds"]
    record["cpu_pct"] = 100 * record["cpu"] / record["wall"]
    record["gpu_pct"] = sum(record["gpu"]) / max(1, len(record["gpu"]))
    cache.write_text(json.dumps(record))
    print(label, record["positions"], round(record["pps"], 3), max(record["load"]), flush=True)
    return record


def suite(root, stem):
    work = root / ("bench-" + stem)
    work.mkdir(exist_ok=True)
    series = {}
    for kind in ["search", "cpu", "default"]:
        sizes = [1, 2, 3, 4, 6, 8, 12] if kind == "search" else [1, 2, 3, 4]
        n = 24 if kind == "search" else 4
        rows = [trial(root, work, stem, kind, k, n, 38101) for k in sizes]
        best = max(rows, key=lambda r: r["pps"])["workers"]
        series[kind] = rows
        for tag in [stem, stem + "-meter"]:
            trial(root, work, tag, kind, best, n, 38102)
    (work / "finished").write_text(stamp())


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("stem")
    args = parser.parse_args()
    suite(args.root.resolve(), args.stem)
