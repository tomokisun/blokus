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


h30 = "355e3a1b07c7d98c78b89656a84c7ef8ee2443b1"
study = "Training/Results/X2/k14/H30"
faces = [(piece, orientation)
         for piece, count in enumerate([1, 2, 2, 4, 2, 1, 4, 8, 4, 8, 2, 8, 8, 8, 4, 4, 4, 4, 1, 8, 4])
         for orientation in range(count)]


def source(path):
    return subprocess.check_output(["git", "show", f"{h30}:{path}"])


def frozen(path):
    return source(f"{study}/{path}")


def verified(raw, digest):
    if hashlib.sha256(raw).hexdigest() != digest:
        raise ValueError("H30 digest mismatch")
    return raw


def move(action):
    channel, cell = divmod(action, 400)
    piece, index = faces[channel]
    return dict(orientation=dict(piece=piece, index=index), origin=dict(row=cell//20, column=cell%20))


def absolute(placement):
    o = placement["orientation"]
    c = placement["origin"]
    return 400 * faces.index((o["piece"], o["index"])) + c["row"] * 20 + c["column"]


def game_data(name):
    folder = f"study/{name}/"
    report = json.loads(frozen(folder + "report.json"))
    tables = json.loads(verified(frozen(folder + "tables.json"), report["tables_sha256"]))
    raw = verified(gzip.decompress(frozen(folder + "games.jsonl.gz")), report["archive_sha256"])
    draws = json.loads(verified(gzip.decompress(frozen(folder + "draws.json.gz")), report["draws_sha256"]))
    games = raw.splitlines()
    assert len(tables) == len(games) == len(draws) == report["games"]
    if "D1" in name:
        assert report["profiles"]["D1"] == json.loads(frozen("level30.json"))["rust"]
    for index, (table, game, events) in enumerate(zip(tables, games, draws)):
        row = json.loads(game)
        assert row["index"] == index
        assert [row["scores"][key] for key in ["blue", "yellow", "red", "green"]] == table["scores"]
        assert [event["ply"] for event in events] == [i for i, role in enumerate(table["names"]) if role == "D1"]
        yield table, row, events


def panel(mode):
    root = f"swift/search-{mode}"
    report = json.loads(frozen(root + ".json"))
    data = verified(frozen(root + ".jsonl.gz"), report["archive"])
    rows = list(map(json.loads, gzip.decompress(data).splitlines()))
    assert len(rows) == report["matches"] == 1152
    assert all(row["used"] == 4096 and not row["capped"] and not row["forced"] for row in rows)
    return {(row["game"], row["ply"]): (row["seed"], row["choice"]) for row in rows}


def opening_probes(root):
    settings = json.loads(frozen("level30.json"))
    verified(source(settings["opening"]["helper"]), settings["opening"]["helper_sha256"])
    net = settings["network"]
    verified(Path(net["index"]).read_bytes(), net["index_sha256"])
    verified((Path(net["asset"]) / "main.mlirb").read_bytes(), net["main_mlirb_sha256"])
    draws = json.loads(frozen("swift/draw.json"))
    selected = panel("default")
    assert selected == panel("cpu") and len(selected) == 1152
    probes, subset, groups = [], [], []
    for name, offset, count in [("D1", 0, 4176), ("three-D1", 4176, 384)]:
        cases = []
        for i, (table, row, events) in enumerate(game_data(name)):
            seed = table["seed"]
            moves = row["record"]["moves"]
            groups.append(dict(game=i + offset, gameSeed=seed, record=row["record"],
                               scores=row["scores"], roles=table["names"]))
            for event in events:
                ply = event["ply"]
                assert ply < 4 and not event["hit"] and absolute(moves[ply]) == event["chosen"]
                request = probe(i + offset, moves, ply, seed_at(seed, ply), wire(moves[ply]))
                request["gameSeed"] = seed
                if (i + offset, ply) in selected:
                    assert selected[i, ply] == (request["seed"], request["expected"])
                    subset.append(request)
                probes.append(request)
                cases.append(dict(gameSeed=seed, ply=ply, budget=4096, winner=event["winner"],
                                  chosen=event["chosen"],
                                  children=[dict(index=c, visits=n, q=q) for c, n, q in event["candidates"]]))
        payload = "".join(json.dumps(c, separators=(",", ":")) + "\n" for c in cases).encode()
        assert len(cases) == count == draws[name]["count"]
        verified(payload, draws[name]["sha256"])
        (root / f"{name}-draws.jsonl").write_bytes(payload)
    write(probes, root / "30.jsonl", 4560)
    write(subset, root / "30-cpu.jsonl", 1152)
    write(groups, root / "30-games.jsonl", 4304)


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
    opening_probes(root)
