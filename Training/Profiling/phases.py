import argparse
from collections import defaultdict
import csv
import json
from pathlib import Path


def summarize(path):
    totals = defaultdict(lambda: [0] * 7)
    counts = defaultdict(int)
    with path.open() as stream:
        for index, stage, *fields in csv.reader(stream):
            key = str(int(index) % 28 + 1) if stage == "move" else stage
            for i, field in enumerate(fields):
                totals[key][i] += int(field)
            counts[key] += 1
    rows = {}
    for label, fields in totals.items():
        *primary, wait, total = fields
        if total < sum(primary):
            raise ValueError(f"Overlapping phase intervals for {label}")
        costs = primary + [total - sum(primary), wait]
        names = ["moves", "evaluation", "playouts", "encoding", "inference", "other", "queue_subset"]
        rows[label] = dict(samples=counts[label], total_ns=total,
                           shares_pct={k: round(n * 100 / total, 3) for k, n in zip(names, costs)})
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=Path)
    result = summarize(parser.parse_args().path)
    print(json.dumps(result, indent=2))
