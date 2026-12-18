import argparse
import json
from pathlib import Path

import torch

import engine


def probe(args, dtype):
    output = args.output / str(dtype).split(".")[-1]
    count = len(args.games.read_bytes().splitlines())
    options = engine.parser().parse_args([
        "mixed", str(output), str(args.compact), str(args.guided),
        "--device", args.device, "--games", str(count), "--seed", str(args.seed),
        "--batch", str(args.batch), "--inflight", str(args.inflight), "--workers", str(args.workers),
        "--library", str(args.library),
    ])
    engine.execute(options, probe=args.games, dtype=dtype)
    with (output / "moves.jsonl").open() as stream:
        return [json.loads(line) for line in stream]


def compare(reference, candidate):
    counts = {27: [0, 0], 28: [0, 0]}
    for original, result in zip(reference, candidate, strict=True):
        level, seed, move = original
        if result[:2] != [level, seed]:
            raise ValueError("Different probe order")
        counts[level][0] += int(move == result[2])
        counts[level][1] += 1
    return {level: dict(matched=matched, positions=n, agreement=matched / n,
                        passed=matched * 100 >= 99 * n) for level, (matched, n) in counts.items()}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for key in ["games", "compact", "guided", "output"]:
        parser.add_argument(key, type=Path)
    parser.add_argument("--device", choices=["mps", "cuda", "cpu"], default="mps")
    parser.add_argument("--seed", type=int, default=38106)
    parser.add_argument("--batch", type=int, default=256)
    parser.add_argument("--inflight", type=int, default=32)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--library", type=Path, default=engine.library_path())
    parser.add_argument("--reduced", choices=["float16", "bfloat16"], nargs="+", default=["float16"])
    args = parser.parse_args()
    baseline = probe(args, torch.float32)
    result = {}
    for name in args.reduced:
        result[name] = compare(baseline, probe(args, getattr(torch, name)))
        print(name, json.dumps(result[name]), flush=True)
    (args.output / "agreement.json").write_text(json.dumps(result, indent=2) + "\n")
