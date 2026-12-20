import argparse
import csv
import hashlib
import json
from pathlib import Path
from statistics import mean

from release_probes import seed_at
from table_trials import filename, loss, offsets, opponents, plan, rates, ratings, refinement, seats, totals, verify


def load(root, stage):
    folder = root / stage
    events = refinement(root) if stage == "refine" else plan(stage)
    for request in events:
        file = filename(folder, request)
        yield verify(json.loads(file.read_bytes()), request)


def group(samples):
    groups = {}
    for sample in samples:
        key = sample["mode"], sample["proxy"], tuple(sample["opponents"])
        groups.setdefault(key, []).extend(sample["results"])
    return groups


def screen(root, stage):
    groups = group(load(root, stage))
    if stage == "refine":
        initial = group(load(root, "screen"))
        for key, rows in groups.items():
            rows.extend(initial[key])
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


def previous_screen(file, stage):
    with file.open(newline="") as stream:
        for row in csv.DictReader(stream):
            if row["stage"] != stage:
                continue
            proxy = row["proxy"]
            level = int(proxy) if proxy != "base" else proxy
            yield (row["mode"], level, int(row["rival"]), int(row["other_1"]),
                   int(row["other_2"]), float(row["loss"]))


def selected_tables(root, selection=None):
    winners = {}
    for stage in ["base", "refine"]:
        rows = previous_screen(selection, stage) if selection else screen(root, stage)
        for row in rows:
            mode, level, *lineup = row[:5]
            key = mode, level
            if key not in winners or row[-1] < winners[key][-1]:
                winners[key] = tuple(lineup), row[-1]
    assert len(winners) == 9
    selected = {}
    for mode in offsets:
        base = winners[mode, "base"][0]
        for level in range(1, 31):
            if (mode, level) in winners:
                selected[mode, level] = winners[mode, level][0]
            else:
                selected[mode, level] = opponents(level, base)
    return selected


def write_screen(root, output):
    output.mkdir(exist_ok=True, parents=True)
    with (output / "screen.csv").open("w", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["stage", "mode", "proxy", "rival", "other_1", "other_2", "games", "first",
                         "top_two", "vs_rival", "loss"])
        for stage in ["base", "screen", "refine"]:
            for row in screen(root, stage):
                writer.writerow([stage] + [round(v, 8) if isinstance(v, float) else v for v in row])


def summarize(root, output, selection=None):
    if selection:
        output.mkdir(exist_ok=True, parents=True)
    else:
        write_screen(root, output)
    selected = selected_tables(root, selection)
    checks = list(load(root, "check"))
    for sample in checks:
        key = sample["mode"], sample["proxy"]
        assert all(r["seed"] == seed_at(sample["seed"], i+1) for i, r in enumerate(sample["results"]))
        assert tuple(sample["opponents"]) == selected[key], (key, sample["opponents"], selected[key])
    welcome, ladder = checks[0], group(checks[1:])
    assert len(ladder) == 90 and len(welcome["results"]) == 32768
    seeds = [row["seed"] for sample in checks for row in sample["results"]]
    assert len(seeds) == len(set(seeds)) == 78848
    validation_seeds = set(seeds)
    if selection:
        trials = [(count, seed) for stage in ["base", "screen"]
                  for _, _, count, seed, _ in plan(stage)]
        trials += [(32, 22053000 + 100 * group + block) for group in range(6) for block in range(3)]
        for count, seed in set(trials):
            assert validation_seeds.isdisjoint(seed_at(seed, i + 1) for i in range(count))
    else:
        for stage in ["base", "screen", "refine"]:
            for sample in load(root, stage):
                assert validation_seeds.isdisjoint(row["seed"] for row in sample["results"])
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
    parser.add_argument("--selection", type=Path)
    args = parser.parse_args()
    summarize(args.raw, args.output, args.selection)
