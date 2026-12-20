import argparse
import csv
import hashlib
import json
from pathlib import Path
from statistics import mean

from table_trials import filename, offsets, opponents, plan, ratings, seats, verify


def load(root, stage):
    folder = root / stage
    for request in plan(stage):
        file = filename(folder, request)
        yield verify(json.loads(file.read_bytes()), request)


def row_score(row):
    scores = [row["scores"][seat] for seat in seats]
    own = scores[row["seat"]]
    rival = scores[row["rival"]]
    place = 1 + sum(score > own for score in scores)
    return int(place == 1), int(place <= 2), (own > rival) + 0.5 * (own == rival)


def totals(rows):
    first, top_two, points = map(sum, zip(*(row_score(row) for row in rows)))
    return len(rows), first, top_two, points


def rates(rows):
    count, *results = totals(rows)
    return tuple(score / count for score in results)


def loss(mode, rates, capped=False):
    first, second, against = rates
    if mode == "normal":
        placement = 1.5 * (first - .30)**2 + (second - .60)**2
        return placement if capped else placement + .75 * (against - .40)**2
    return (first - (.40 if mode == "relief" else .60))**2


def group(samples):
    groups = {}
    for sample in samples:
        key = sample["mode"], sample["proxy"], tuple(sample["opponents"])
        groups.setdefault(key, []).extend(sample["results"])
    return groups


def screen(root, stage):
    groups = group(load(root, stage))
    if stage == "base":
        for mode, variations in offsets.items():
            for adjustment in variations:
                levels = [4] if mode == "welcome" else range(1, 28)
                points = [rates(groups[mode, level, opponents(level, adjustment)]) for level in levels]
                avg = tuple(map(mean, zip(*points)))
                objective = loss(mode, avg) + .12 * mean(loss(mode, row) for row in points)
                yield mode, "base", *adjustment, sum(len(groups[mode, level, opponents(level, adjustment)])
                    for level in levels), *avg, objective
    else:
        for (mode, level, lineup), rows in groups.items():
            avg = rates(rows)
            yield mode, level, *lineup, len(rows), *avg, loss(mode, avg, capped=level == 30)


def summarize(root, output):
    output.mkdir(exist_ok=True, parents=True)
    with (output / "screen.csv").open("w", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["mode", "proxy", "rival", "other_1", "other_2", "games", "first",
                         "top_two", "vs_rival", "loss"])
        for stage in ["base", "screen"]:
            for row in screen(root, stage):
                writer.writerow([round(v, 8) if isinstance(v, float) else v for v in row])
    checks = list(load(root, "check"))
    welcome, ladder = checks[0], group(checks[1:])
    assert len(ladder) == 90 and len(welcome["results"]) == 32768
    seeds = [row["seed"] for sample in checks for row in sample["results"]]
    assert len(seeds) == len(set(seeds))
    digest = hashlib.sha256(json.dumps(checks, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    print("held out", len(seeds), "unique games", digest)
    print("welcome", welcome["opponents"], rates(welcome["results"]))
    with (output / "tables.csv").open("w", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["mode", "level", "elo", "rival", "other_1", "other_2", "seat",
                         "games", "first", "top_two", "vs_rival_points"])
        writer.writerow(["start", 4, ratings[3], *welcome["opponents"], "blue", *totals(welcome["results"])])
        for (mode, level, lineup), rows in ladder.items():
            assert len(rows) == 512
            for i, seat in enumerate(seats):
                chunk = [row for row in rows if row["seat"] == i]
                if mode == "welcome" and i > 0:
                    assert not chunk
                    continue
                assert len(chunk) == (512 if mode == "welcome" else 128)
                writer.writerow([mode, level, ratings[level-1], *lineup, seat, *totals(chunk)])
            if level >= 28:
                print(mode, level, lineup, rates(rows))
    for mode in offsets:
        rows = [row for key, items in ladder.items() if key[0] == mode for row in items]
        print(mode, len(rows), rates(rows))
        for i, seat in enumerate(seats):
            subset = [row for row in rows if row["seat"] == i]
            if subset:
                print(seat, rates(subset))


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("raw", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    summarize(args.raw, args.output)
