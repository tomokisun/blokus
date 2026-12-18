import argparse
from collections import Counter
import json
import math
from pathlib import Path

import numpy as np


scale = 400 / math.log(10)


def read(log):
    anchors = None
    records = []
    for line in log.read_text().splitlines():
        if line.startswith("anchors "):
            anchors = json.loads(line.removeprefix("anchors "))
        elif line.startswith("game "):
            _, seed, seats, scores = line.split()
            records.append((int(seed), seats.split(","), [int(v) for v in scores.split(",")]))
    if not anchors or not records or len(records) % 16:
        raise ValueError("A complete series of rotated games and fixed anchors is required")
    if len(set(r[0] for r in records)) != len(records):
        raise ValueError("Repeated seed")
    for start in range(0, len(records), 4):
        group = records[start:start + 4]
        for i, (_, seats, scores) in enumerate(group):
            if len(scores) != 4 or len(seats) != 4 or seats != group[0][1][i:] + group[0][1][:i]:
                raise ValueError("Incomplete seat rotation")
    return anchors, records


def comparisons(anchors, games):
    candidate = games[0][1][0]
    counts = np.zeros((len(games), 3))
    points = np.zeros_like(counts)
    previous = Counter()
    for row, (_, seats, scores) in enumerate(games):
        if seats.count(candidate) != 1:
            raise ValueError("Each table must have one challenger")
        index = seats.index(candidate)
        for seat, opponent in enumerate(seats):
            if seat == index:
                continue
            gap = len(anchors) - int(opponent)
            if gap not in range(3):
                raise ValueError("Unexpected anchor")
            counts[row, gap] += 1
            won = scores[index] > scores[seat]
            drawn = scores[index] == scores[seat]
            points[row, gap] += won + 0.5 * drawn
            if gap == 0:
                previous["wins" if won else "draws" if drawn else "losses"] += 1
    if np.any(counts.sum(axis=0) != len(games) * np.array([2.25, 0.5, 0.25])):
        raise ValueError("Unexpected opponent distribution")
    return candidate, counts, points, previous


def fit(points, counts, offsets):
    gap = np.zeros_like(points)
    for _ in range(12):
        probability = 1 / (1 + np.exp((offsets - gap[..., None]) / scale))
        residual = points - (counts * probability).sum(axis=-1)
        curvature = (counts * probability * (1 - probability)).sum(axis=-1)
        if np.any(curvature <= 0):
            raise ValueError("Separation in the rating fit")
        gap += scale * residual / curvature
        if np.max(np.abs(residual)) < 1e-8:
            break
    return gap


def summary(points, counts, offsets, draws):
    totals = points.sum(axis=1)
    estimate = float(fit(totals.sum(), counts.sum(axis=0), offsets))
    expected = 1 / (1 + np.exp((offsets - estimate) / scale))
    residuals = totals - (counts * expected).sum(axis=1)
    curvature = (counts * expected * (1 - expected)).sum()
    se = scale * math.sqrt(np.square(residuals).sum()) / curvature
    block_points = totals.reshape(-1, 4).sum(axis=1)
    block_counts = counts.reshape(-1, 4, counts.shape[1]).sum(axis=1)
    estimates = fit(block_points[draws].sum(axis=1), block_counts[draws].sum(axis=1), offsets)
    return {
        "gap": estimate,
        "game_se": se,
        "game_ci95": [estimate - 1.96 * se, estimate + 1.96 * se],
        "rotation_bootstrap_ci95": np.quantile(estimates, [0.025, 0.975]).tolist(),
    }


def results(anchors, games):
    name, counts, points, previous = comparisons(anchors, games)
    offsets = np.array(anchors[-3:][::-1]) - anchors[-1]
    blocks = len(games) // 4
    rng = np.random.default_rng(271115)
    draws = rng.integers(blocks, size=(5000, blocks))
    direct = summary(points[:, :1], counts[:, :1], offsets[:1], draws)
    mixed = summary(points, counts, offsets, draws)
    return {
        "challenger": name,
        "previous_level": len(anchors),
        "games": len(games),
        "games_per_seat": blocks,
        "versus_previous": {**previous, "points": points[:, 0].sum() / counts[:, 0].sum(), **direct},
        "fixed_anchors": {**mixed, "elo": anchors[-1] + mixed["gap"]},
        "strength_pass": all(r["gap"] >= 50 and r["game_ci95"][0] >= 25 for r in (direct, mixed)),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    print(json.dumps(results(*read(args.log)), indent=2))
