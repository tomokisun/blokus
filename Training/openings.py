import argparse
from collections import defaultdict
import json
from pathlib import Path


seats = ("blue", "yellow", "red", "green")


def anchor(index, distance):
    return {"row": 17 - distance if index in (0, 3) else distance,
            "column": 17 - distance if index in (2, 3) else distance}


def book(path):
    with path.open() as file:
        games = [json.loads(line) for line in file]
    samples = defaultdict(list)
    background = defaultdict(list)
    for game in games[:len(games) - 2 * max(4, len(games) // 16)]:
        moves = game["record"]["moves"]
        scores = game["scores"]
        if any(move["orientation"]["piece"] != 17 for move in moves[:4]):
            continue
        for index, seat in enumerate(seats):
            if game["levels"][seat] < 25:
                continue
            second, third = moves[index + 4], moves[index + 8]
            z, shape = second["orientation"], third["orientation"]
            if z["piece"] != 20 or shape["piece"] not in (14, 16):
                continue
            if second["origin"] != anchor(index, 3) or third["origin"] != anchor(index, 6):
                continue
            points = sum((scores[seat] > s) + 0.5 * (scores[seat] == s)
                         for other, s in scores.items() if other != seat) / 3
            key = (seat, z["index"], "t5" if shape["piece"] == 14 else "v5", shape["index"])
            samples[key].append(points)
            background[seat].append(points)

    for seat in seats:
        mean = sum(background[seat]) / len(background[seat])
        for key, results in sorted(samples.items()):
            if key[0] != seat or len(results) < 128:
                continue
            _, direction, piece, orientation = key
            value = (sum(results) + 80 * mean) / (len(results) + 80)
            print(f"    Line(.{seat}, {direction}, .{piece}, {orientation}, {value:.6f}),")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("games", type=Path)
    book(parser.parse_args().games)
