import argparse
from collections import Counter
import hashlib
from itertools import islice
import json
import mmap
from pathlib import Path
import re
import struct
import subprocess
import tempfile


def lines(path):
    with path.open("rb") as stream:
        for index, line in enumerate(stream):
            row = json.loads(line)
            if row["index"] != index:
                raise ValueError("Unexpected game order")
            yield row


def fixtures():
    source = Path(__file__).resolve().parents[2] / "Tests/KadoNeuralTests/Refined.json"
    for row in json.loads(source.read_text()):
        yield {"record": row["record"]}


def fingerprints(path, seen):
    with path.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
        if data[:8] != b"KADXPOS1":
            raise ValueError("Unexpected oracle")
        pos, count, terminal = 8, 0, 0
        while pos < len(data):
            header = data[pos:pos + 6]
            pos += 10
            for _ in range(4):
                size, = struct.unpack_from("<H", data, pos)
                pos += 2 + 4 * size
            end = pos + 400 * 4 + 208 * 4
            if header[0] < 4:
                seen.add(hashlib.sha256(header + data[pos:end]).digest())
                count += 1
            else:
                terminal += 1
            pos = end
        if pos != len(data):
            raise ValueError("Partial oracle row")
    return count, terminal


def compare(swift, engine, root, records, seen):
    total = Counter()
    while batch := list(islice(records, 1024)):
        with tempfile.TemporaryDirectory(dir=root) as temp:
            games = Path(temp) / "games.jsonl"
            output = Path(temp) / "positions.kadx"
            with games.open("w") as stream:
                for index, record in enumerate(batch):
                    record["index"] = index
                    stream.write(json.dumps(record, separators=(",", ":")) + "\n")
            subprocess.run([swift, "differential", games, output], check=True, stdout=subprocess.DEVNULL)
            report = subprocess.check_output([engine, "diff", output], text=True)
            fields = {name: int(value) for name, value in re.findall(r"(\w+): (\d+)", report)}
            moves, terminals = fingerprints(output, seen)
            if (fields["moves"], fields["games"]) != (moves, terminals) or terminals != len(batch):
                raise ValueError("Coverage mismatch")
            total.update(fields)
            print(total["games"], total["positions"], flush=True)
    if not total:
        raise ValueError("Empty input")
    return dict(total)


def run(root, swift, engine, mixed):
    sources = {"search": lines(root / "legacy.jsonl"), "neural": lines(root / "historical/neural.jsonl"),
               "tree_fixtures": fixtures(), "published_trees": lines(mixed)}
    seen = set()
    report = {}
    total = Counter()
    for key, content in sources.items():
        report[key] = compare(swift, engine, root, content, seen)
        total.update(report[key])
    report.update(total=dict(total), distinct_active=len(seen))
    if len(seen) < 200000:
        raise ValueError("Fewer than 200,000 distinct active inputs")
    (root / "coverage.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for name in ["root", "swift", "engine", "mixed"]:
        parser.add_argument(name, type=Path)
    run(**vars(parser.parse_args()))
