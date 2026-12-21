import argparse
import hashlib
import json
from pathlib import Path

from release_probes import seed_at
from table_trials import filename, plan, row_score, run, seats, totals, verify


def describe(rows):
    first = [row for row in rows if row_score(row)[0]]
    tied = [list(row["scores"].values()).count(max(row["scores"].values())) for row in first]
    winners = {n: tied.count(n) for n in range(1, 5)}
    count, wins, top_two, points = totals(rows)
    assert sum(winners.values()) == wins
    return dict(games=count, first=wins, shared_first=wins - winners[1], first_by_winners=winners,
                top_two=top_two, points=points)


def sample(directory, requests):
    rows = []
    for request in requests:
        block = verify(json.loads(filename(directory, request).read_bytes()), request)
        assert block["opponents"] == [30, 30, 28]
        for index, row in enumerate(block["results"]):
            assert row["seed"] == seed_at(block["seed"], index + 1)
            rows.append(row)
    assert len(rows) == 512
    return rows


def summary(rows):
    parts = [describe([row for row in rows if row["seat"] == i]) for i in range(4)]
    assert all(item["games"] * 4 == len(rows) for item in parts)
    digest = hashlib.sha256(json.dumps(rows, sort_keys=True, separators=(",", ":")).encode())
    return dict(sha256=digest.hexdigest(), total=describe(rows), seats=dict(zip(seats, parts)))


def study(root, binary, workers):
    initial = [item for item in plan("check") if item[:2] == ("normal", 30)]
    repeat = [("normal", 30, 32, seed, ()) for seed in range(22069000, 22069016)]
    used = {seed_at(seed, index + 1) for stage in ["check", "screen", "base"]
            for _, _, count, seed, _ in plan(stage) for index in range(count)}
    used.update(seed_at(22053000 + group * 100 + block, i + 1)
                for group in range(6) for block in range(3) for i in range(32))
    fresh = {seed_at(seed, index + 1) for _, _, count, seed, _ in repeat for index in range(count)}
    assert len(fresh) == 512 and fresh.isdisjoint(used)
    before = sample(root / "check", initial)
    folder = root / "ceiling"
    folder.mkdir(exist_ok=True)
    for request in repeat:
        run(binary, folder, request, workers)
    after = sample(folder, repeat)
    return dict(proxy=30, opponents=[30, 30, 28], initial=summary(before), repeat=summary(after),
                combined=summary(before + after))


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("tables", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--executable", type=Path, default=Path(".build/release/KadoCalibration"))
    parser.add_argument("--workers", type=int, choices=range(1, 5), default=2)
    args = parser.parse_args()
    result = study(args.tables, args.executable, args.workers)
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(result["combined"]["total"])
