import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
from statistics import median


def handoffs(path):
    data = path.read_bytes()
    events = [json.loads(line) for line in data.splitlines()]
    ticks = [event for event in events if event["event"] == "frame"]
    landings = {event["frame"] for event in events if event["event"] == "settle"}
    moves = [event for event in events if event["event"] == "place" and len(event["pattern"]) == 6]
    if not moves:
        raise ValueError(f"{path} has no five-square placement")
    for move in moves:
        start = move["time"]
        end = start + 0.340
        if move["frame"] not in landings:
            raise ValueError(f"{path} has no matching visual landing")
        if not ticks or ticks[0]["time"] >= start or ticks[-1]["time"] < end:
            raise ValueError(f"{path} ends before the full handoff can be checked")
        frames = [tick for tick in ticks if start <= tick["time"] < end]
        if not frames or any(b["frame"] != a["frame"] + 1 for a, b in zip(frames, frames[1:])):
            raise ValueError(f"{path} has missing display samples")
        intervals = [tick["intervalMS"] for tick in frames]
        if not all(math.isfinite(gap) and gap > 0 for gap in intervals):
            raise ValueError(f"{path} has invalid display timestamps")
        yield {
            "trace": path.name,
            "sha256": sha256(data).hexdigest(),
            "frame": move["frame"],
            "intervalsMS": intervals,
        }


def report(paths, limit):
    rows = [row for path in paths for row in handoffs(path)]
    intervals = [gap for row in rows for gap in row["intervalsMS"]]
    return {
        "limitMS": limit,
        "windowMS": 340,
        "placements": len(rows),
        "intervals": len(intervals),
        "medianMS": median(intervals),
        "maxMS": max(intervals),
        "overLimit": sum(gap > limit for gap in intervals),
        "samples": rows,
    }


def main():
    parser = argparse.ArgumentParser(description="Check every five-square impact in display traces.")
    parser.add_argument("traces", nargs="+", type=Path)
    parser.add_argument("--limit-ms", type=float, default=16.7)
    parser.add_argument("--report-only", action="store_true")
    args = parser.parse_args()
    if not math.isfinite(args.limit_ms) or args.limit_ms <= 0:
        parser.error("Expected a positive frame interval")
    result = report(sorted({path.resolve() for path in args.traces}), args.limit_ms)
    print(json.dumps(result, indent=2))
    if result["overLimit"] and not args.report_only:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
