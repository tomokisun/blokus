import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess

from summary import distribution


def measure(command):
    started = datetime.now(timezone.utc)
    loads = [os.getloadavg()[0]]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while process.poll() is None:
            try:
                process.wait(timeout=.2)
            except subprocess.TimeoutExpired:
                loads.append(os.getloadavg()[0])
        payload = process.stdout.read()
        if process.returncode:
            raise RuntimeError("Stage measurement failed")
    loads.append(os.getloadavg()[0])
    return dict(values=json.loads(payload), load=[min(loads), sum(loads) / len(loads), max(loads)],
                utc=started.isoformat(timespec="seconds"))


def stages(root, engine):
    tools = {"swift": [root / "profiling/stages/.build/release/KadoTraining", "stages"], "rust": [engine]}
    records = root / "stage-games.jsonl"
    games = (root / "corpus.jsonl").read_bytes().splitlines(keepends=True)[:64]
    records.write_bytes(b"".join(games))
    reports = []
    for index in range(6):
        seed = 39100 + index
        pair = dict(seed=seed)
        for key in list(tools)[::1 if index % 2 == 0 else -1]:
            pair[key] = measure([*tools[key], records, str(seed)])
        for stage, entry in pair["swift"]["values"].items():
            if entry["checksum"] != pair["rust"]["values"][stage]["checksum"]:
                raise ValueError(f"Different {stage} result for {seed}")
        reports.append(pair)
        print("verified", seed, flush=True)
    summary = {}
    for stage in reports[0]["swift"]["values"]:
        costs = {}
        for metric in ["wall", "cpu"]:
            first = [pair["swift"]["values"][stage][metric] for pair in reports]
            second = [pair["rust"]["values"][stage][metric] for pair in reports]
            costs[metric] = dict(swift_s=sum(first) / 1e9, rust_s=sum(second) / 1e9,
                                 ratio=distribution([a / b for a, b in zip(first, second)]))
        summary[stage] = costs
    result = dict(games=len(games), positions=sum(len(json.loads(g)["record"]["moves"]) for g in games),
                  summary=summary, pairs=reports)
    (root / "blocks/stages.json").write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("engine", type=Path)
    args = parser.parse_args()
    stages(args.root.resolve(), args.engine.resolve())
