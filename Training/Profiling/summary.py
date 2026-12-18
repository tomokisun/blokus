import argparse
import json
from pathlib import Path
from statistics import mean


phases = ["moves", "evaluation", "playouts", "encoding", "inference", "other"]


def phase_table(ns, queued, positions):
    total = sum(ns)
    if not total or min(ns) < 0 or queued > ns[4]:
        raise ValueError("Inconsistent timing breakdown")
    timings = dict(zip(phases, ns))
    timings["queue_subset"] = queued
    return dict(share_pct={key: value * 100 / total for key, value in timings.items()},
                us_per_decision={key: value / positions / 1000 for key, value in timings.items()})


def swift(folder):
    stem = folder.name.removeprefix("bench-")
    sweep = []
    selected = {}
    for mode in ["search", "cpu", "default"]:
        trials = []
        for path in sorted(folder.glob(f"{stem}-{mode}-*-38101.json")):
            row = json.loads(path.read_text())
            trials.append(row)
        workers = [1, 2, 3, 4, 6, 8, 12] if mode == "search" else [1, 2, 3, 4]
        if sorted(item["workers"] for item in trials) != workers:
            raise ValueError(f"Incomplete {mode} sweep")
        best = max(trials, key=lambda sample: sample["pps"])
        suffix = f'{mode}-{best["workers"]}-{best["games"]}-38102'
        slow = folder / f"{stem}-meter-{suffix}"
        fast = folder / f"{stem}-{suffix}"
        records = [[item["recorded"] for item in json.loads(path.with_suffix(".resume").read_text())]
                   for path in (slow, fast)]
        if records[0] != records[1]:
            raise ValueError("Signposts changed the games")
        paired = [json.loads(path.with_suffix(".json").read_text()) for path in (fast, slow)]
        for row in trials + paired:
            loads = row.pop("load")
            if max(loads) >= 4:
                raise ValueError("Invalid load in accepted trial")
            row.update(load_min=min(loads), load_mean=mean(loads), load_max=max(loads), load_samples=len(loads),
                       gpu_samples=len(row.pop("gpu")))
            values = row.pop("phase_ns")
            if values[6]:
                row["timing"] = phase_table(values[:5] + [values[6] - sum(values[:5])], values[5], row["positions"])
            sweep.append(row)
        selected[mode] = dict(**paired[0], timing=paired[1]["timing"])
    return dict(measurements=sweep, selected=selected)


def rust(path):
    rows = json.loads(path.read_text())
    selected = {}
    for name in ["search", "mixed"]:
        measured = [m for m in rows if m["config"]["mode"] == name and m["config"]["seed"] == 38102]
        speed = max((m for m in measured if not m["profile"]), key=lambda m: m["games"])
        profile, = [m for m in measured if m["profile"]]
        if speed["config"] != profile["config"] or speed["decisions"] != profile["decisions"]:
            raise ValueError("Inconsistent matched benchmark")
        timing = phase_table(profile["phase_ns"], profile["queue_ns"], profile["decisions"])
        selected[name] = dict(**speed, timing=timing)
    return dict(measurements=rows, selected=selected)


def comparison(reference, engine):
    costs = {}
    for name, baseline in reference["selected"].items():
        candidate = engine["selected"]["search" if name == "search" else "mixed"]
        original = baseline["timing"]["us_per_decision"]
        revised = candidate["timing"]["us_per_decision"]
        paired = {key: original[key] / revised[key] for key in phases if revised[key] and original[key]}
        costs[name] = dict(positions_ratio=candidate["positions_second"] / baseline["pps"],
                           games_ratio=candidate["games_hour"] / baseline["games_hour"],
                           stage_ratios=paired)
    return costs


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--swift-only", action="store_true")
    args = parser.parse_args()
    reference = swift(args.root / "bench-original")
    data = {"swift": reference}
    if not args.swift_only:
        engine = rust(args.root / "bench-engine/results.json")
        data.update(rust=engine, speedups=comparison(reference, engine))
    print(json.dumps(data, indent=2))
