import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess


def replay(exe, games, output, device, count, stride, seed, reference):
    if count <= 0 or stride <= 0 or count % 28:
        raise ValueError("Use complete cycles of 28 levels")
    output.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha256()
    levels = Counter()
    for start in range(0, count, stride):
        length = min(stride, count - start)
        folder = output / f"{start:06d}"
        if not folder.exists():
            pending = output / f"{start:06d}.pending"
            subprocess.run([exe, "decisions", str(start), str(length), str(seed), device, games, pending],
                           check=True)
            pending.rename(folder)
        path = folder / "decisions.jsonl"
        result = path.read_bytes()
        rows = result.splitlines()
        if len(rows) != length:
            raise ValueError(f"Incomplete sample at {start}")
        if reference:
            recorded = (reference / folder.name / path.name).read_bytes()
            if result != recorded:
                for i, (a, b) in enumerate(zip(rows, recorded.splitlines(), strict=True)):
                    if a != b:
                        left, right = json.loads(a), json.loads(b)
                        fields = [k for k in left if left[k] != right[k]]
                        raise ValueError(f"Mismatch at {start+i} in {fields}")
                raise ValueError("Noncanonical record")
        for line in rows:
            row = json.loads(line)
            if row["move"] != row["reference"]["move"] or row["move"] != row["territory"]["move"]:
                raise ValueError("Analyser received the wrong move")
            levels[row["level"]] += 1
        digest.update(result)
        print("checked", start + length, "of", count, flush=True)
    if levels != Counter({level: count // 28 for level in range(1, 29)}):
        raise ValueError("Coverage mismatch")
    print("decisions", count, "analyses", count * 2, "sha256", digest.hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("exe", type=Path)
    parser.add_argument("games", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--count", type=int, default=50400)
    parser.add_argument("--stride", type=int, default=1680)
    parser.add_argument("--seed", type=int, default=38105)
    parser.add_argument("--device", choices=["cpu", "default"], default="cpu")
    replay(**vars(parser.parse_args()))
