import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
from statistics import median

from recorded_tables import later_turns
from verify_level_game import stats


def stream(root):
    games = []
    for request in later_turns(root):
        game = request["game"]
        if game == len(games):
            games.append([])
        games[game].append(request)
    assert len(games) == 4304
    for index, moves in enumerate(games):
        offset = (index * 7) % len(moves)
        games[index] = moves[offset:] + moves[:offset]
    for turn in range(max(map(len, games))):
        for moves in games:
            if len(moves) > turn:
                yield moves[turn]


def write_input(path, rows):
    data = [json.dumps(row, separators=(",", ":"), sort_keys=True) for row in rows]
    path.write_text("\n".join(data)+"\n")


def batches(root, count):
    rows = []
    for request in stream(root):
        rows.append(request)
        if len(rows) == count:
            yield rows
            rows = []
    if rows:
        yield rows


def audit(binary, root, output, batch_size, limit):
    output.mkdir(parents=True, exist_ok=True)
    choices, observed = hashlib.sha256(), hashlib.sha256()
    mismatches = []
    times = []
    players = Counter()
    for index, requests in enumerate(batches(root, batch_size)):
        if limit and index >= limit:
            print("Partial run", len(times), "decisions")
            return
        path = output / f"turns-{index:04d}.jsonl"
        if not path.exists():
            probes = output / "positions.jsonl"
            write_input(probes, requests)
            temporary = path.with_suffix(".partial")
            with temporary.open("wb") as result:
                process = subprocess.run([binary, "30", probes], stdout=result)
            if process.returncode not in (0, 2):
                raise RuntimeError(f"Search stopped in batch {index}")
            assert len(temporary.read_bytes().splitlines()) == len(requests)
            temporary.replace(path)
            probes.unlink()
        answers = list(map(json.loads, path.read_bytes().splitlines()))
        assert len(answers) == len(requests)
        for original, actual in zip(requests, answers):
            assert all(original[k] == actual[k] for k in ["game", "seat", "seed", "ply"])
            assert original["ply"] >= 4 and 0 < actual["milliseconds"] < 10000
            players[actual["seat"]] += 1
            times.append(actual["milliseconds"])
            if original["expected"] != actual["move"]:
                mismatches.append(dict(actual, expected=original["expected"]))
            for destination, action in ((choices, original["expected"]), (observed, actual["move"])):
                destination.update(f"{actual['game']} {actual['ply']} {actual['seed']} {action}\n".encode())
        print(index, len(times), "decisions", len(mismatches), "differences",
              round(median(times[-batch_size:]), 1), "ms median", flush=True)
    assert len(times) == json.loads((root / "records.json").read_bytes())["candidate_moves"] - 4560
    summary = dict(decisions=len(times), matches=len(times)-len(mismatches), differences=mismatches,
                   requested_sha256=choices.hexdigest(), observed_sha256=observed.hexdigest(),
                   milliseconds=stats(times), seats=dict(players))
    (output/"summary.json").write_text(json.dumps(summary, indent=2)+"\n")
    if mismatches:
        raise ValueError("Unresolved recorded decisions")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--batch-size", type=int, default=240)
    parser.add_argument("--limit", type=int)
    options = parser.parse_args()
    audit(options.binary, options.root, options.output, options.batch_size, options.limit)
