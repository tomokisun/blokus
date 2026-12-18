import csv
import hashlib
import json
from collections import defaultdict
from pathlib import Path
import sys

from device import collect, summarize


def combine(directories):
    samples = defaultdict(list)
    matched = defaultdict(dict)
    launches = []
    inputs = []
    offset = 0
    for directory in directories:
        result = json.loads((directory / "result.json").read_text())
        spec = result["inputs"]
        for prior in inputs:
            if any(prior[k] != spec[k] for k in ("original", "optimized", "corpus", "size")):
                raise ValueError("Different builds or corpus")
            if spec["seed"] == prior["seed"]:
                raise ValueError("Repeated seed")
        inputs.append(spec)
        for record in result["launches"]:
            index = record["block"]
            tag = record["build"]
            device = record["device"]
            path = directory / f"{device}-{index:02d}-{tag}"
            if hashlib.sha256((path / "decisions.jsonl").read_bytes()).hexdigest() != record["digest"]:
                raise ValueError(f"Changed decisions in {path}")
            with (path / "times.csv").open() as stream:
                totals = collect(csv.DictReader(stream), samples, matched, tag, device, index + offset)
            if totals != record["ns"]:
                raise ValueError(f"Timing data changed in {path}")
            launches.append(dict(record, seed=spec["seed"]))
        offset += spec["blocks"]
    summary = summarize(samples, matched, offset)
    return dict(inputs=inputs, launches=launches, levels=summary)


if __name__ == "__main__":
    print(json.dumps(combine([Path(name) for name in sys.argv[1:]]), separators=(",", ":")))
