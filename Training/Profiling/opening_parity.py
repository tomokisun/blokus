import argparse
import base64
import collections
import gzip
import hashlib
import json
import os
from pathlib import Path
import random
import struct
import subprocess

from release_probes import absolute, frozen, game_data, move, probe, seed_at, source, verified, wire, write


def digest(data):
    return hashlib.sha256(data).hexdigest()


def signature(rows):
    return digest(json.dumps(rows, sort_keys=True, separators=(",", ":")).encode())


def prefixes():
    early, later = {()}, set()

    def absorb(lines):
        for line in lines:
            early.update(tuple(line[:i]) for i in range(1, 4))
            later.update(tuple(line[:i]) for i in range(4, 8))

    history = "Training/Results/X2/k12/H28/study/"
    for name in ("screen", "holdout"):
        data = json.loads(source(history + name + ".json"))
        records = verified(gzip.decompress(base64.b64decode(data["groups"])), data["sha256"])
        absorb(line for group in json.loads(records) for line in group["moves"])
    early.update(tuple(p) for p, _ in json.loads(source(history + "book.json"))["entries"] if len(p) < 4)
    previous = "Training/Results/X2/k14/H29/study/"
    for name in ("D2", "three-D2"):
        archive = gzip.decompress(source(previous + name + "/games.jsonl.gz"))
        absorb([absolute(m) for m in json.loads(row)["record"]["moves"][:7]]
               for row in archive.splitlines())
    extra = json.loads(gzip.decompress(source(previous + "variety.json.gz")))
    absorb(line for group in extra["groups"] for line, _ in group["results"])
    assert len(early) == 1000
    paths = sorted(early, key=lambda x: (len(x), x))
    for i in range(4, 8):
        paths.extend(sorted(p for p in later if len(p) == i)[:6])
    rng = random.Random(14304096516)
    cases = [dict(game=i, gameSeed=rng.getrandbits(63), moves=[move(code) for code in path])
             for i, path in enumerate(paths)]
    meta = json.loads(frozen("swift/prefixes.json"))
    assert signature(cases) == meta["plan"]["sha256"]
    raw = verified(gzip.decompress(frozen("swift/prefixes.jsonl.gz")), meta["sha256"])
    traces = list(map(json.loads, raw.splitlines()))
    assert len(traces) == len(cases) == 1024
    queries, expected, probes = [], [], []
    for case, event in zip(cases, traces):
        seed, moves = case["gameSeed"], case["moves"]
        n = len(moves)
        assert event["seed"] == seed_at(seed, n) and event["game"] == case["game"]
        assert event["ply"] == n and event["used"] == 4096 and not event["capped"]
        work = event["work"]
        assert work["sampled"] == (n < 4)
        queries.append(dict(seed=seed, prefix=[absolute(m) for m in moves],
                            winner=work["winner"], children=work["children"]))
        expected.append([event["choice"], int(n < 4)])
        row = probe(event["game"], moves, n, event["seed"], event["choice"])
        probes.append(dict(row, gameSeed=seed))
    assert signature(queries) == meta["input_sha256"] and signature(expected) == meta["rust_sha256"]
    return queries, expected, probes


def opening_cases(arm):
    def bits(value):
        return struct.unpack("<Q", struct.pack("<d", value))[0]

    queries, expected = [], []
    for table, game, draws in game_data(arm):
        for draw in draws:
            children = [[wire(move(code)), n, bits(q)] for code, n, q in draw["candidates"]]
            prefix = [absolute(m) for m in game["record"]["moves"][:draw["ply"]]]
            queries.append(dict(seed=table["seed"], prefix=prefix, winner=wire(move(draw["winner"])),
                                children=children))
            expected.append([wire(move(draw["chosen"])), 1])
    return queries, expected


def build(folder):
    design = json.loads(frozen("design.json"))["inputs"]
    revision = design["revision"]
    if not (folder / "Training/Engine").exists():
        archive = subprocess.check_output(["git", "archive", revision, "Training/Engine"])
        subprocess.run(["tar", "-xf", "-", "-C", folder], input=archive, check=True)
    engine = folder / "Training/Engine"
    original = (engine / "pipeline/src/games.rs").read_bytes()
    start = original.index(b"    mod variety {")
    sampler = original[start:original.index(b"\n    }\n", start) + 7]
    verified(sampler, design["sampler_sha256"])
    start = original.index(b"    pub(super) fn opening_moves(")
    include = folder / "root.rs"
    include.write_bytes(sampler + original[start:original.index(b"\n    }\n", start) + 7])
    driver = folder / "H30Sampler.rs"
    driver.write_bytes(source("Training/Profiling/H30Sampler.rs"))
    target = folder / "target"
    flags = ["cargo", "build", "-j", "2", "--release", "--workspace", "--locked",
             "--message-format=json", "--target-dir", target]
    log = subprocess.check_output(flags, cwd=engine)
    rows = list(map(json.loads, log.splitlines()))
    libs = {item["target"]["name"]: file for item in rows if item["reason"] == "compiler-artifact"
            for file in item["filenames"] if file.endswith(".rlib")}
    rustc = ["rustc", "--edition=2024", "-C", "opt-level=3", "-L", "dependency=" + str(target/"release/deps")]
    for lib in ("kado_rules", "kado_search", "kado_pipeline", "serde", "serde_json"):
        rustc += ["--extern", lib + "=" + libs[lib]]
    subprocess.run([*rustc, driver, "-o", folder/"rust"], env=dict(os.environ, H30_ORIGINAL=str(include)), check=True)
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    swift = ["xcrun", "--sdk", "macosx", "swiftc", "-sdk", sdk, "-swift-version", "6", "-parse-as-library", "-O", "-j", "1", "-package-name",
             Path.cwd().name.replace("-", "_"), "-target", "arm64-apple-macosx27.0", "-I", ".build/release",
             ".build/release/KadoRules.o", ".build/release/KadoAI.o", "Training/Profiling/OpeningReplay.swift"]
    subprocess.run([*swift, "-o", folder/"swift"], check=True)


def verify(folder):
    style = json.loads(frozen("level30.json"))["rust"]["style"]
    cases, answers, inputs = prefixes()
    write(inputs, folder/"prefix.jsonl", 1024)
    result = {}
    for arm in ("D1", "three-D1", "prefixes"):
        queries, expected = (cases, answers) if arm == "prefixes" else opening_cases(arm)
        rust = json.loads(subprocess.check_output([folder/"rust"], input=json.dumps([style, queries]).encode()))
        swift = json.loads(subprocess.check_output([folder/"swift"], input=json.dumps(queries).encode()))
        assert swift == rust == expected
        counts = collections.Counter(len(q["prefix"]) for q in queries)
        changed = sum(q["winner"] != decision for q, (decision, _) in zip(queries, expected))
        result[arm] = dict(positions=len(queries), sampled=sum(event for _, event in expected),
                           changed=changed, by_ply=dict(sorted(counts.items())), swift=signature(swift),
                           rust=signature(rust), recorded=signature(expected))
    return result


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("--build", action="store_true")
    args = parser.parse_args()
    output = args.directory.resolve()
    output.mkdir(exist_ok=True, parents=True)
    if args.build:
        build(output)
    report = verify(output)
    (output / "parity.json").write_text(json.dumps(report, indent=2) + "\n")
    print(report)
