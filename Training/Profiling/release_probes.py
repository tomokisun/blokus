import argparse
import collections
import gzip
import hashlib
import json
from pathlib import Path
import random
import subprocess


def unpack(target, revision, *paths):
    target.mkdir(parents=True)
    data = subprocess.check_output(["git", "archive", revision, "Package.swift", "Sources", "Tests", "Training/Export", *paths])
    subprocess.run(["tar", "-xf", "-", "-C", target], input=data, check=True)


def prepare(root):
    legacy, reference = root / "legacy", root / "reference"
    unpack(legacy, "46cb1fd")
    unpack(reference, "9ab422eb", "Training/Engine")
    script = legacy / "Training/Export/Export.swift"
    indices = random.Random(92314).sample(range(4096), 64)
    text = script.read_text().replace("let seats = teachers.lineup(index: index)",
        f"let source = {indices}[index]\n    let seats = teachers.lineup(index: source)")
    script.write_text(text.replace("seed &+ UInt64(index)", "seed &+ UInt64(source)"))
    flags = ["swift", "build", "-c", "release", "-j", "4", "--product"]
    subprocess.run([*flags, "KadoTraining"], cwd=legacy, check=True)
    games = root / "games.jsonl"
    subprocess.run([legacy/".build/release/KadoTraining", "neural", "64", "271111", games], check=True)
    script = reference / "Sources/KadoCalibration/SpatialTape.swift"
    hook = "        end.word(Self.wire(move))"
    emit = r'        FileHandle.standardError.write(Data("F1 \(index) \(ply) \(seed) \(Self.wire(move))\n".utf8))'
    text = script.read_text()
    assert text.count(hook) == 1
    script.write_text(text.replace(hook, emit + "\n" + hook))
    subprocess.run([*flags, "KadoCalibration"], cwd=reference, check=True)
    engine = reference / "Training/Engine"
    subprocess.run(["cargo", "build", "--locked", "-j", "2", "--release", "--target-dir", "target"],
                   cwd=engine, check=True)
    command = [reference/".build/release/KadoCalibration", "x2", "tape", "level29", games, "16"]
    log = root / "reference.log"
    with log.open("wb") as messages, subprocess.Popen(command, stdout=subprocess.PIPE, stderr=messages) as process:
        oracle = subprocess.run([engine/"target/release/kado-engine", "spatial-tape"], stdin=process.stdout,
                                stdout=subprocess.PIPE, check=True)
        process.stdout.close()
        if process.wait():
            raise RuntimeError("Reference replay failed")
    frozen = subprocess.check_output(["git", "show", "9ab422eb:Training/Results/X2/M31/served-tape.json"])
    assert json.loads(oracle.stdout) == json.loads(frozen)
    choices = [line[3:] for line in log.read_text().splitlines() if line.startswith("F1 ")]
    (root / "expected29.tsv").write_text("\n".join(choices) + "\n")


def probe(game, moves, ply, seed, expected):
    return dict(game=game, record=dict(setup="fourCorners", moves=moves[:ply]), ply=ply,
                seed=seed, expected=expected)


def core_games(games, reference):
    assert hashlib.sha256(games.read_bytes()).hexdigest() == "c96e1ef79eb81f1fecf4d1fcd4c9338f71d0574a368504847851d6062494a208"
    choices = iter(reference.read_text().splitlines())
    for i, row in enumerate(games.read_text().splitlines()[:16]):
        moves = json.loads(row)["record"]["moves"]
        for j in range(len(moves)):
            game, ply, seed, expected = map(int, next(choices).split())
            assert (i, j) == (game, ply)
            yield probe(game, moves, ply, seed, expected)
    assert next(choices, None) is None


def wire(move):
    orientation = move["orientation"]
    origin = move["origin"]
    return (orientation["piece"] << 12) | (orientation["index"] << 9) | (origin["row"] * 20 + origin["column"])


def seed_at(seed, ply):
    mask = (1 << 64) - 1
    state = (seed + (ply + 1) * 0x9e3779b97f4a7c15) & mask
    state = ((state ^ (state >> 30)) * 0xbf58476d1ce4e5b9) & mask
    state = ((state ^ (state >> 27)) * 0x94d049bb133111eb) & mask
    return state ^ (state >> 31)


def deep_games():
    def original(path):
        ref = "76027981c0890c144411a1994d2b8a80c36db431:Training/Results/X2/k14/H25/final/"
        return subprocess.check_output(["git", "show", ref + path])

    spec = json.loads(original("level30.json"))["network"]
    asset = Path("Sources/KadoNeural")
    assert hashlib.sha256((asset/"KadoSpatial.aimodel/main.mlirb").read_bytes()).hexdigest() == spec["main_mlirb_sha256"]
    assert hashlib.sha256((asset/"KadoSpatial.json").read_bytes()).hexdigest() == spec["index_sha256"]
    tables = json.loads(original("V4096/tables.json"))
    games = list(map(json.loads, gzip.decompress(original("V4096/games.jsonl.gz")).splitlines()))
    samples = list(map(json.loads, gzip.decompress(original("gate-mac.jsonl.gz")).splitlines()))
    assert len(games) == len(tables) == len(samples) == 2088
    seats = collections.Counter()
    for i, (table, row, sample) in enumerate(zip(tables, games, samples)):
        ply, seed = sample["ply"], sample["seed"]
        assert not sample["capped"] and not sample["forced"] and sample["used"] == 4096
        assert row["index"] == sample["game"] == i and seed == seed_at(table["seed"], ply)
        seat = table["names"].index("V4096")
        seats[seat] += 1
        moves = row["record"]["moves"]
        assert wire(moves[ply]) == sample["choice"]
        yield probe(i, moves, ply, seed, sample["choice"])
    assert seats == {i: 522 for i in range(4)}


def write(rows, path, expected):
    data = [json.dumps(row, separators=(",", ":"), sort_keys=True) for row in rows]
    assert len(data) == expected
    path.write_text("\n".join(data) + "\n")
    print(path.name, len(data), hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("--prepare", action="store_true")
    args = parser.parse_args()
    root = args.directory.resolve()
    if args.prepare:
        prepare(root)
    write(core_games(root / "games.jsonl", root / "expected29.tsv"), root / "29.jsonl", 1182)
    write(deep_games(), root / "30.jsonl", 2088)
