import argparse
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
import time


ratings = [800, 852, 914, 980, 1043, 1096, 1152, 1213, 1275, 1331,
           1396, 1460, 1517, 1575, 1628, 1683, 1744, 1815, 1904, 1991,
           2049, 2113, 2174, 2245, 2307, 2357, 2421, 2508, 2564, 2624]
offsets = {
    "normal": [(85, -31, -210), (85, -30, -240), (85, -31, -230), (85, -30, -220)],
    "relief": [(-20, -130, -250), (-20, -130, -200), (-20, -130, -220),
               (-25, -130, -190), (-20, -120, -200)],
    "welcome": [(-100, -190, -210), (-130, -190, -190)],
}
upper = [
    ("normal", 28, [(29, 28, 24), (29, 27, 24), (29, 28, 25)]),
    ("relief", 28, [(28, 26, 25), (28, 26, 26)]),
    ("relief", 29, [(29, 27, 26), (29, 27, 27), (29, 28, 26)]),
    ("normal", 29, [(30, 28, 25), (30, 29, 25), (30, 29, 26), (30, 28, 26)]),
    ("normal", 30, [(30, 30, 29), (30, 30, 28), (30, 30, 27)]),
    ("relief", 30, [(30, 29, 27), (30, 28, 28), (30, 28, 27), (30, 27, 27)]),
]
seats = ["blue", "yellow", "red", "green"]


def opponents(level, adjustment):
    return tuple(min(range(1, 31), key=lambda i: abs(ratings[i - 1] - ratings[level - 1] - delta))
                 for delta in adjustment)


def plan(stage):
    if stage == "base":
        for i, (mode, choices) in enumerate(offsets.items()):
            for level in ([4] if mode == "welcome" else range(1, 28)):
                count = 32768 if mode == "welcome" else 1024 if level <= 20 else 64
                for lineup in dict.fromkeys(opponents(level, option) for option in choices):
                    yield mode, level, count, 22052000 + 100 * i + level, lineup
    elif stage == "screen":
        for block in range(2):
            for i, (mode, level, choices) in enumerate(upper):
                for lineup in choices:
                    yield mode, level, 16, 22051000 + 100 * block + i, lineup
    elif stage == "check":
        yield "welcome", 4, 32768, 22059004, ()
        for level in range(1, 31):
            chunk = 32 if level >= 28 else 128 if level >= 25 else 512
            for block in range(512 // chunk):
                for i, mode in enumerate(offsets):
                    yield mode, level, chunk, 22060000 + 1000 * i + 20 * level + block, ()


def verify(data, request):
    mode, level, count, seed, roles = request
    if (data["mode"], data["proxy"], data["seed"]) != (mode, level, seed):
        raise ValueError("Wrong trial")
    if roles and data["opponents"] != list(roles):
        raise ValueError("Wrong seat mix")
    rows = data["results"]
    if len(rows) != count or len(set(row["seed"] for row in rows)) != count:
        raise ValueError("Incomplete sample or repeated seed")
    if mode == "normal" and level < 30 and data["opponents"][0] <= level:
        raise ValueError("Missing stronger rival")
    for row in rows:
        if row["seat"] == row["rival"] or set(row["scores"]) != set(seats):
            raise ValueError("Invalid seats")
    if mode == "welcome":
        if any(row["seat"] != 0 for row in rows):
            raise ValueError("Welcome player must open")
    else:
        for start in range(0, count, 4):
            if Counter(row["seat"] for row in rows[start:start + 4]) != Counter(range(4)):
                raise ValueError("Incomplete colour cycle")
    return data


def filename(folder, request):
    mode, level, count, seed, roles = request
    return folder / ("-".join(map(str, (mode, level, count, seed, *roles))) + ".json")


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


def refinement(root, start=28, stop=30):
    for index, (mode, level, choices) in enumerate(upper):
        if not start <= level <= stop:
            continue
        scores = {}
        for lineup in choices:
            rows = []
            for block in range(2):
                request = mode, level, 16, 22051000 + 100 * block + index, lineup
                file = filename(root / "screen", request)
                rows.extend(verify(json.loads(file.read_text()), request)["results"])
            scores[lineup] = loss(mode, rates(rows), capped=level == 30)
        winners = sorted(choices, key=scores.get)[:2]
        for block in range(3):
            for lineup in winners:
                yield mode, level, 32, 22053000 + 100 * index + block, lineup


def run(binary, folder, request, workers):
    file = filename(folder, request)
    if file.exists():
        verify(json.loads(file.read_text()), request)
        return
    mode, level, count, seed, roles = request
    args = list(map(str, [mode, level, count, seed, *roles]))
    start = time.monotonic()
    data = subprocess.check_output(
        [binary, "table", *args], env=dict(os.environ, KADO_SKILL_WORKERS=str(workers)))
    verify(json.loads(data), request)
    temporary = file.with_suffix(".partial")
    temporary.write_bytes(data)
    temporary.replace(file)
    print(file.name, round(time.monotonic() - start, 3), "seconds", flush=True)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("stage", choices=["base", "screen", "refine", "check"])
    parser.add_argument("--executable", type=Path, default=Path(".build/release/KadoCalibration"))
    parser.add_argument("--workers", type=int, choices=range(1, 5), default=2)
    parser.add_argument("--from-level", type=int, default=1)
    parser.add_argument("--through-level", type=int, default=30)
    parser.add_argument("--mode", choices=list(offsets))
    args = parser.parse_args()
    output = args.directory / args.stage
    output.mkdir(exist_ok=True, parents=True)
    requests = (refinement(args.directory, args.from_level, args.through_level)
                if args.stage == "refine" else plan(args.stage))
    for request in requests:
        if args.from_level <= request[1] <= args.through_level and args.mode in (None, request[0]):
            run(args.executable, output, request, args.workers)
