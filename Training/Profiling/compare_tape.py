import argparse
from collections import Counter
import json
from pathlib import Path
import struct


def compare(tape, choices):
    counts = Counter()
    layout = struct.Struct("<BQIII")
    with tape.open("rb") as records, choices.open() as predictions:
        if records.read(8) != b"KADXNET1":
            raise ValueError("Expected a tree trace")
        while data := records.read(layout.size):
            level, seed, _, chosen, size = layout.unpack(data)
            if len(records.read(size)) != size:
                raise ValueError("Truncated payload")
            actual = json.loads(next(predictions))
            if actual[:2] != [level, seed]:
                raise ValueError("Probe order differs from the Swift tape")
            counts[level, actual[2] == chosen] += 1
    for level in [27, 28]:
        total = counts[level, True] + counts[level, False]
        if not total:
            raise ValueError("Empty comparison")
        print(level, "matched", counts[level, True], "of", total)


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("tape", type=Path)
    cli.add_argument("choices", type=Path)
    compare(**vars(cli.parse_args()))
