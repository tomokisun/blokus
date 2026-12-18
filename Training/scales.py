import argparse
from pathlib import Path

import numpy as np

from dataset import records


def fit(rows, expert):
    for start, stop in zip([0, 8, 16, 28, 40, 48, 56, 64], [8, 16, 28, 40, 48, 56, 64, 84]):
        selected = rows[(rows["teacher"] == expert) & (rows["ply"] >= start) &
                        (rows["ply"] < stop) & (rows["legal"] > 1) & (rows["choice"] < 32)]
        priors = selected["priors"].copy()
        target = selected["choice"].copy()
        if not len(target):
            raise ValueError(f"Missing targets between plies {start} and {stop}")

        def loss(temperature):
            scores = priors * temperature
            return np.mean(np.log(np.exp(scores).sum(axis=1)) - scores[np.arange(len(target)), target])

        scale = min(np.geomspace(0.15, 14, 48), key=loss)
        print(start, stop, len(target), round(scale, 3), round(float(loss(scale)), 3))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("positions", type=Path)
    parser.add_argument("--expert", type=int, choices=[26, 102], default=102)
    args = parser.parse_args()
    data = records(args.positions)
    fit(data[data["game"] < 512], args.expert)
