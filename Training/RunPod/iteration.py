import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


root = Path(__file__).resolve().parents[1]
python = [sys.executable, "-u"]


def now():
    return datetime.now(timezone.utc).isoformat()


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def validate(plan, smoke):
    if not 1 <= plan["workers"] <= 12:
        raise ValueError("Use 1 to 12 search workers")
    if plan.get("overlap") and plan["workers"] > 10:
        raise ValueError("Reserve two threads for concurrent inference")
    if plan["games"] <= 8 or plan["generations"] < 1 or plan["epochs"] < 1:
        raise ValueError("Insufficient training examples or steps")
    if plan["arena_games"] % 4 or plan["arena_games"] < (4 if smoke else 512):
        raise ValueError("Use complete four-seat rotations")
    if not smoke and plan["teacher_multiplier"] < 3:
        raise ValueError("Use teacher-strength visits")
    if not smoke and (not os.getenv("RUNPOD_POD_ID") or not os.path.ismount("/workspace")):
        raise RuntimeError("A Pod and a mounted /workspace volume are required")


def run(command, directory, label, durations):
    started = time.perf_counter()
    print(now(), label, flush=True)
    log = directory / (label + ".log")
    with log.open("x") as stream:
        task = subprocess.run(command, cwd=root, stdout=stream, stderr=subprocess.STDOUT)
    if task.returncode:
        raise RuntimeError(f"{label} failed with {task.returncode}, see {log}")
    durations[label] = time.perf_counter() - started


def generate(directory, initial, plan, number, smoke):
    started = now()
    durations = {}
    teacher = directory / "teacher.pt"
    shutil.copyfile(initial, teacher)
    device = "mps" if smoke else "cuda"
    seed = plan["seed"] + 1_000_000 * number
    flags = ["--workers", str(plan["workers"]), "--inflight", str(plan["inflight"]),
             "--batch", str(plan["batch"]), "--device", device]
    if smoke:
        flags.append("--tiny")
    if plan.get("overlap"):
        flags.append("--overlap")
    records = directory / "data"
    challenger = directory / "candidate.pt"
    arena = directory / "arena"
    target = Path(os.environ.get("CARGO_TARGET_DIR", root / "Engine/target"))
    binary = target / "release/kado-engine"
    run([*python, "engine.py", "selfplay", records, teacher, "--games", str(plan["games"]),
         "--seed", str(seed), "--encode", "--multiplier", str(plan["teacher_multiplier"]), *flags],
        directory, "selfplay", durations)
    run([binary, "replay", records / "teachers.jsonl"], directory, "replay", durations)
    run([*python, "check.py", records / "positions.bin", records / "owners.bin"],
        directory, "verify", durations)
    run([*python, "train.py", records / "positions.bin", challenger, "--initial", teacher,
         "--owners", records / "owners.bin", "--visits", records / "visits.bin",
         "--epochs", str(plan["epochs"]), "--batch", str(plan["train_batch"]), "--device", device,
         "--lr", str(plan["lr"]), "--seed", str(seed + 400000)], directory, "train", durations)
    run([*python, "engine.py", "arena", arena, teacher, challenger, "--games", str(plan["arena_games"]),
         "--seed", str(seed + 500000), *flags], directory, "arena", durations)
    run([binary, "replay", arena / "teachers.jsonl"], directory, "arena-replay", durations)
    run([*python, "arena.py", arena, *(["--smoke"] if smoke else [])], directory, "score", durations)
    gate = json.loads((directory / "score.log").read_text())
    winner = challenger if not smoke and gate["survivor"] == "challenger" else teacher
    checkpoint = directory / "checkpoint.pt"
    shutil.copyfile(winner, checkpoint)
    hashes = {str(path.relative_to(directory)): digest(path)
              for path in sorted(directory.rglob("*")) if path.is_file()}
    report = dict(number=number, smoke=smoke, started=started, finished=now(), plan=plan, gate=gate,
                  source_sha256=hashes["teacher.pt"], files=hashes, durations=durations)
    (directory / "generation.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report), flush=True)


def recipe(plan):
    return {key: value for key, value in plan.items() if key not in {"generations", "timeout_seconds"}}


def verify_generation(complete, initial, plan, number, smoke):
    report = json.loads((complete / "generation.json").read_text())
    if (report["number"] != number or recipe(report["plan"]) != recipe(plan)
            or report["smoke"] != smoke or report["source_sha256"] != digest(initial)
            or report["files"]["teacher.pt"] != report["source_sha256"]):
        raise ValueError("Incompatible prior generation")
    for key in ("teacher.pt", "candidate.pt", "checkpoint.pt", "data/teachers.jsonl",
                "data/positions.bin", "data/owners.bin", "data/visits.bin",
                "arena/teachers.jsonl", "arena/seats.jsonl"):
        if report["files"][key] != digest(complete / key):
            raise ValueError(f"Changed generation file {key}")


def iterate(destination, initial, smoke):
    plan_name = "smoke.json" if smoke else "plan.json"
    plan = json.loads(Path(__file__).with_name(plan_name).read_text())
    validate(plan, smoke)
    destination.mkdir(parents=True, exist_ok=True)
    for number in range(plan["generations"]):
        complete = destination / f"g{number:04d}"
        if complete.exists():
            verify_generation(complete, initial, plan, number, smoke)
            print("verified existing checkpoint", complete)
        else:
            pending = Path(tempfile.mkdtemp(dir=destination, prefix=complete.name + ".partial-"))
            generate(pending, initial, plan, number, smoke)
            pending.rename(complete)
        initial = complete / "checkpoint.pt"


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("destination", type=Path)
    parser.add_argument("initial", type=Path)
    parser.add_argument("--smoke", action="store_true")
    args = parser.parse_args()
    iterate(args.destination.resolve(), args.initial.resolve(strict=True), args.smoke)
