import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

from continuation_replay import write_input
from release_probes import frozen, h30, probe, seed_at, source, unpack, verified, wire


def build(work, spec):
    package = work / "reference"
    unpack(package, h30)
    swift, opening = spec["swift"], spec["opening"]
    helper = Path(opening["helper"]).name
    (package / helper).write_bytes(verified(source(opening["helper"]), opening["helper_sha256"]))
    for filename in ["K6Network.swift", "K6Search.swift"]:
        path = f'{swift["implementation"]}:Sources/KadoCalibration/{filename}'
        raw = subprocess.check_output(["git", "show", path])
        (package / filename).write_bytes(verified(raw, swift["source_sha256"][filename]))
    for patch in opening["validation_patches"]:
        subprocess.run(["patch", "-s", "-p1"], input=source(patch), cwd=package, check=True)
    verified((package / "K6Search.swift").read_bytes(), opening["validation_search_sha256"])
    driver = source("Training/Profiling/H25Split.swift").decode()
    key = "budget: budget, strategy: .k6Route8)"
    assert driver.count(key) == 1
    (package / "Probe.swift").write_text(driver.replace(key, key[:-1] + ", openingD1: true)"))
    subprocess.run(["swift", "build", "-c", "release", "-j", "2", "--target", "KadoNeural"],
                   cwd=package, check=True)
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    lib = Path(".build/release")
    subprocess.run(["swiftc", "-parse-as-library", "-O", "-j", "1", "-whole-module-optimization",
                    "-num-threads", "1", "-swift-version", "6", "-package-name", package.name,
                    "-sdk", sdk, "-target", "arm64-apple-macosx27.0", "-I", lib, lib/"KadoAI.o", lib/"KadoRules.o",
                    lib/"KadoNeural.o", "Sources/KadoAI/RandomStream.swift", helper, "K6Network.swift",
                    "K6Search.swift", "Probe.swift", "-o", work/"H30"], cwd=package, check=True)


def cases(games, differences):
    records = games.read_bytes().splitlines()
    requests = []
    for row in differences:
        index, ply = row["game"], row["ply"]
        game = json.loads(records[index])
        seed = game["gameSeed"]
        moves = game["record"]["moves"]
        assert game["game"] == index and ply >= 4 and seed_at(seed, ply) == row["seed"]
        assert wire(moves[ply]) == row["expected"] != row["move"]
        request = probe(index, moves, ply, row["seed"], row["expected"])
        requests.append(dict(request, gameSeed=seed))
    return requests


def compare(work, binary, games, differences):
    spec = json.loads(frozen("level30.json"))
    path = Path(spec["network"]["asset"]).resolve()
    verified((path / "main.mlirb").read_bytes(), spec["network"]["main_mlirb_sha256"])
    if not (work / "H30").exists():
        with tempfile.TemporaryDirectory(dir=work) as temporary:
            build(Path(temporary), spec)
            (Path(temporary) / "H30").replace(work / "H30")
    rows = sorted(differences, key=lambda row: (row["game"], row["ply"]))
    requests = cases(games, rows)
    inputs = work / "positions.jsonl"
    write_input(inputs, requests)
    keys = ["game", "ply", "seed"]
    plan = work / "plan.json"
    plan.write_text(json.dumps([{k: row[k] for k in keys} for row in requests]))
    result = [{k: row[k] for k in keys + ["seat", "expected", "move"]} for row in rows]
    assert rows and len(rows) == len({(item["game"], item["ply"]) for item in result})
    for route in ["default", "cpu"]:
        reference = subprocess.check_output(
            [work/"H30", path, games, plan, route, "4096"], env=dict(os.environ, KADO_K6_MAX_IN_FLIGHT="2"))
        (work / f"reference-{route}.jsonl").write_bytes(reference)
        extra = ["--cpu"] if route == "cpu" else []
        app = subprocess.run([binary, "30", inputs, *extra], capture_output=True)
        (work / f"app-{route}.jsonl").write_bytes(app.stdout)
        (work / f"app-{route}.log").write_bytes(app.stderr)
        original = list(map(json.loads, reference.splitlines()))
        actual = list(map(json.loads, app.stdout.splitlines()))
        assert len(result) == len(original) == len(actual)
        for sample, old, new in zip(result, original, actual):
            assert all(sample[k] == old[k] == new[k] for k in keys)
            assert not old["forced"] and not old["capped"] and old["used"] == 4096 and old["mode"] == route
            assert route != "cpu" or old["work"]["wideCalls"] == 0
            sample[route] = dict(k14=old["choice"], app=new["move"])
        assert app.returncode == (2 if any(s["expected"] != s[route]["app"] for s in result) else 0)
    report = dict(h30=h30, validation_search_sha256=spec["opening"]["validation_search_sha256"],
                  positions=len(result), decisions=result)
    (work / "routes.json").write_text(json.dumps(report, indent=2)+"\n")
    for sample in result:
        assert sample["default"]["app"] == sample["move"]
        assert all(sample[r]["k14"] == sample[r]["app"] for r in ["default", "cpu"])
    return report


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("games", type=Path)
    parser.add_argument("comparison", type=Path)
    parser.add_argument("workspace", type=Path)
    args = parser.parse_args()
    summary = json.loads(args.comparison.read_bytes())
    args.workspace.mkdir(parents=True, exist_ok=True)
    checks = compare(args.workspace.resolve(), args.binary, args.games, summary["differences"])
    print("Positions matched against H30 on both Swift routes", checks["positions"])
