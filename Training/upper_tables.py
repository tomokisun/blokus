import argparse
import itertools
import json
from pathlib import Path


def loss(row):
    games = row["games"]
    first = row["first"] / games
    top_two = row["top_two"] / games
    against_red = row["points_vs_red"] / games
    return 1.5 * (first - 0.30) ** 2 + (top_two - 0.60) ** 2 + 0.75 * (against_red - 0.40) ** 2


def choose(rows):
    options = {level: [] for level in range(25, 29)}
    for row in rows:
        if row["kind"] not in ("screen", "active-ladder"):
            continue
        blue, yellow, red, green = map(int, row["seats"])
        if red == (27 if blue == 25 else 28) and max(yellow, green) <= red:
            options[blue].append(row)
    valid = (plan for plan in itertools.product(*options.values()) if all(
        all(int(a) <= int(b) for a, b in zip(low["seats"], high["seats"]))
        for low, high in zip(plan, plan[1:])
    ))
    return min(valid, key=lambda plan: sum(map(loss, plan)))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("measurements", type=Path)
    rows = json.loads(parser.parse_args().measurements.read_text())
    for row in choose(rows):
        print(row["seed"], *row["seats"], "loss", round(loss(row), 6))
