import argparse
import json
from pathlib import Path

import numpy as np


seats = ["blue", "yellow", "red", "green"]


def outcomes(path):
    metrics = json.loads((path / "metrics.json").read_text())
    if metrics["config"]["mode"] != "arena":
        raise ValueError("Expected an arena run")
    scores = []
    with (path / "teachers.jsonl").open() as records, (path / "seats.jsonl").open() as assignments:
        for index, (line, assignments_line) in enumerate(zip(records, assignments, strict=True)):
            row = json.loads(line)
            position = index % 4
            if row["index"] != index or json.loads(assignments_line) != [int(i == position) for i in range(4)]:
                raise ValueError(f"Invalid seat rotation in game {index}")
            values = [row["scores"][name] for name in seats]
            candidate = values.pop(position)
            scores.append([0.5 if candidate == v else float(candidate > v) for v in values])
    if not scores or len(scores) % 4 or len(scores) != metrics["games"]:
        raise ValueError("Incomplete arena")
    return np.array(scores)


def result(path, *, smoke=False):
    points = outcomes(path)
    if not smoke:
        options = json.loads((path / "metrics.json").read_text())["config"]
        if len(points) < 512 or options.get("tiny") is not False:
            raise ValueError("A production arena needs at least 512 full-budget games")
    pairs = points.size
    wins = int((points == 1).sum())
    draws = int((points == 0.5).sum())
    rotations = points.reshape(-1, 12).mean(axis=1)
    score = float(rotations.mean())
    report = dict(games=len(points), wins=wins, draws=draws, losses=pairs - wins - draws,
                  challenger_points=score, smoke=smoke)
    if not smoke:
        rng = np.random.default_rng(38108)
        resampled = rng.choice(rotations, (5000, len(rotations)), replace=True).mean(axis=1)
        report.update(points_ci95=np.quantile(resampled, [0.025, 0.975]).tolist(),
                      survivor="challenger" if score > 0.5 else "incumbent")
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("arena", type=Path)
    parser.add_argument("--smoke", action="store_true")
    args = parser.parse_args()
    print(json.dumps(result(args.arena, smoke=args.smoke)))
