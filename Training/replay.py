import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile


campaigns = {"search": "training", "neural": "refinement", "tree": "tree-teachers"}


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def canonical(path):
    hashed = hashlib.sha256()
    decisions = 0
    games = 0
    with path.open() as stream:
        for line in stream:
            game = json.loads(line)
            if game["index"] != games or game["record"].pop("human", 0) != 0:
                raise ValueError("Unexpected seat or game sequence")
            games += 1
            decisions += len(game["record"]["moves"])
            data = json.dumps(game, sort_keys=True, separators=(",", ":")) + "\n"
            hashed.update(data.encode())
    return hashed.hexdigest(), games, decisions


def verify(name, path, engine, encode, results):
    reference = json.loads((results / f"{campaigns[name]}.json").read_text())
    expected = reference.get("sha256", reference.get("dataset_sha256"))
    subprocess.run([engine, "replay", path], check=True)
    sha, games, decisions = canonical(path)
    report = dict(campaign=name, games=games, decisions=decisions, file_sha256=digest(path),
                  original_schema_sha256=sha, scores_verified=True)
    if encode:
        with tempfile.TemporaryDirectory(dir=path.parent) as folder:
            subprocess.run([engine, "encode", path, folder], check=True)
            report["binaries"] = {k: digest(Path(folder) / k) for k in ["positions.bin", "owners.bin"]}
    report["matches"] = (games == reference["games"] and decisions == reference["positions"]
                         and sha == expected["teachers.jsonl"]
                         and all(h == expected[k] for k, h in report.get("binaries", {}).items()))
    print(json.dumps(report), flush=True)
    if not report["matches"]:
        raise ValueError("Replayed data do not match the archived campaign")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("name", choices=list(campaigns))
    parser.add_argument("path", type=Path)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--encode", action="store_true")
    parser.add_argument("--results", type=Path, default=Path(__file__).resolve().parent / "Results")
    verify(**vars(parser.parse_args()))
