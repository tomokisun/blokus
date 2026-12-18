import argparse
from collections import defaultdict
import json
from pathlib import Path
from statistics import median


phases = ["moves", "evaluation", "playouts", "encoding", "inference", "other"]


def phase_table(ns, queued, positions):
    total = sum(ns)
    if len(ns) != len(phases) or not total or min(ns) < 0 or not 0 <= queued <= ns[4]:
        raise ValueError("Inconsistent timing breakdown")
    timings = dict(zip(phases, ns))
    timings["queue_subset"] = queued
    return dict(share_pct={key: value * 100 / total for key, value in timings.items()},
                us_per_decision={key: value / positions / 1000 for key, value in timings.items()})


def matching(first, second):
    for field in ["games", "workers", "seed", "mode"]:
        if first[field] != second[field]:
            raise ValueError(f"Unmatched {field}")
    if first["build"] == second["build"] and first["digest"] != second["digest"]:
        raise ValueError("Signposts changed the games")


def paired_breakdown(fast, instrumented):
    matching(fast, instrumented)
    phases = phase_table(instrumented["phase_ns"], instrumented["queued_ns"], instrumented["positions"])
    elapsed_us = fast["wall_s"] * 1e6 / fast["positions"]
    phases["amortized_us"] = {k: v * elapsed_us / 100 for k, v in phases["share_pct"].items()}
    return phases


def swift(folder):
    sweep = json.loads((folder / "sweep.json").read_text())
    selected = {}
    for mode, trials in sweep.items():
        workers = [1, 2, 3, 4, 6, 8, 12] if mode == "search" else [1, 2, 3, 4]
        if sorted(r["workers"] for r in trials) != workers:
            raise ValueError(f"Incomplete {mode} sweep")
        best = max(trials, key=lambda row: row["pps"])
        fast, slow = [json.loads((folder / f"confirm-{mode}-original{ext}/block.json").read_text())
                      for ext in ["", "-meter"]]
        if fast["workers"] != best["workers"]:
            raise ValueError("Worker selection and confirmation differ")
        selected[mode] = dict(fast=fast, profile=slow, phases=paired_breakdown(fast, slow))
    return dict(sweep=sweep, selected=selected)


def distribution(values):
    return dict(median=median(values), low=min(values), high=max(values))


def totals(records):
    positions = sum(r["positions"] for r in records)
    games = sum(r["games"] for r in records)
    wall = sum(r["wall_s"] for r in records)
    cpu = sum(r["cpu_s"] for r in records)
    n = sum(r["samples"] for r in records)
    return dict(positions=positions, games=games, wall_s=wall, cpu_s=cpu,
                pps=positions / wall, games_hour=games * 3600 / wall,
                load=[min(r["load"][0] for r in records),
                      sum(r["load"][1] * r["samples"] for r in records) / n,
                      max(r["load"][2] for r in records)],
                cpu_pct=100 * cpu / wall, gpu_pct=sum(r["gpu_pct"] * r["samples"] for r in records) / n)


def compare(records, candidate):
    groups = defaultdict(list)
    for record in records:
        groups[record["seed"]].append(record)
    if len(groups) < 5:
        raise ValueError("Use at least five matched blocks")
    pairs = []
    originals, candidates = [], []
    for index, (seed, group) in enumerate(groups.items()):
        by_build = {(r["build"], r["profile"]): r for r in group}
        if len(by_build) != len(group) or len(group) not in [2, 4]:
            raise ValueError("Unexpected or duplicate runs")
        order = [r["build"] for r in group if not r["profile"]]
        if order != (["original", candidate] if index % 2 == 0 else [candidate, "original"]):
            raise ValueError("Incorrect block order")
        a, b = by_build["original", False], by_build[candidate, False]
        matching(a, b)
        originals.append(a)
        candidates.append(b)
        row = dict(seed=seed, same_games=a["digest"] == b["digest"], ratio=b["pps"] / a["pps"],
                   cpu_ratio=a["cpu_s"] * b["positions"] / (b["cpu_s"] * a["positions"]))
        if len(group) == 4:
            for tag in ["original", candidate]:
                row[tag] = paired_breakdown(by_build[tag, False], by_build[tag, True])
        pairs.append(row)
    stage_ratios = {}
    for key in phases:
        values = []
        for pair in pairs:
            if candidate not in pair:
                break
            a, b = [pair[tag]["amortized_us"][key] for tag in ["original", candidate]]
            if a > 0 and b > 0:
                values.append(a / b)
        if len(values) == len(pairs):
            stage_ratios[key] = distribution(values)
    report = dict(speedup=distribution([p["ratio"] for p in pairs]),
                  cpu_ratio=distribution([p["cpu_ratio"] for p in pairs]),
                  identical=sum(p["same_games"] for p in pairs), stage_ratios=stage_ratios,
                  baseline=totals(originals), candidate=totals(candidates), pairs=pairs, records=records)
    if candidate == "optimized" and report["identical"] != len(pairs):
        raise ValueError("Optimized Swift diverged")
    return report


def paired(records, candidate):
    groups = defaultdict(list)
    for record in records:
        groups[record["mode"]].append(record)
    return {mode: compare(group, candidate) for mode, group in groups.items()}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("kind", choices=["swift", "rust", "optimized", "final"])
    args = parser.parse_args()
    folder = args.root / "blocks"
    if args.kind == "swift":
        body = swift(folder)
    elif args.kind == "final":
        files = ["rust-search-profile.json", "tuned-profile.json"]
        records = [row for name in files for row in json.loads((folder / name).read_text())]
        body = paired(records, "rust")
    else:
        path = folder / f"{args.kind}-profile.json"
        body = paired(json.loads(path.read_text()), args.kind)
    print(json.dumps(body, indent=2))
