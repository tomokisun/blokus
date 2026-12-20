import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from release_probes import game_data, probe, seed_at, wire, write


def pairs(n):
    return n * (n - 1) // 2


def replay(runner, inputs, output):
    with inputs.open("rb") as source, output.open("wb") as destination:
        subprocess.run([runner], stdin=source, stdout=destination, check=True)
    return list(map(json.loads, output.read_bytes().splitlines()))


def controls(root):
    for name in ["AA", "three-Plain"]:
        for table, row, _ in game_data(name):
            yield dict(game=row["index"], gameSeed=table["seed"], record=row["record"],
                       scores=row["scores"], roles=table["names"])


def variety(groups):
    prefixes = Counter(tuple(wire(move) for move in row["record"]["moves"][:16]) for row in groups)
    return dict(games=len(groups), prefixes=len(prefixes), equal_pairs=sum(map(pairs, prefixes.values())),
                total_pairs=pairs(len(groups)))


def check(root, runner):
    write(controls(root), root/"controls.jsonl", 4304)
    a = replay(runner, root/"30-games.jsonl", root/"turns.jsonl")
    b = replay(runner, root/"controls.jsonl", root/"control-turns.jsonl")
    games = list(map(json.loads, (root/"30-games.jsonl").read_bytes().splitlines()))
    control = list(map(json.loads, (root/"controls.jsonl").read_bytes().splitlines()))
    assert len(a) == len(b) == len(games) == len(control) == 4304
    assert all(g["gameSeed"] == c["gameSeed"] for g, c in zip(games, control))
    assert all(not r["plies"] for r in b)
    assert sum(len(row["openings"]) for row in a) == 4560
    assert sum(row["moves"] for row in a+b) == 628903
    assert all(i == item["game"] == row["game"] for i, (item, row) in enumerate(zip(games, a)))
    for i, sample in enumerate(a):
        assert sample["openings"] == [p for p in sample["plies"] if p < 4]
        assert len(sample["players"]) == len(sample["plies"])
    result = dict(games=len(a+b), moves=sum(row["moves"] for row in a+b), scores=4*len(a+b),
                  candidate_moves=sum(len(row["plies"]) for row in a),
                  after_pass=sum(row["afterPass"] for row in a), d1=variety(games[4176:]),
                  plain=variety(control[4176:]), turns_sha256=hashlib.sha256((root/"turns.jsonl").read_bytes()).hexdigest())
    assert (result["plain"]["equal_pairs"], result["d1"]["equal_pairs"]) == (6725, 286)
    (root/"records.json").write_text(json.dumps(result, indent=2)+"\n")
    return result


def later_turns(root):
    with (root/"30-games.jsonl").open("rb") as games, (root/"turns.jsonl").open("rb") as turns:
        for game, turn in zip(map(json.loads, games), map(json.loads, turns)):
            assert game["game"] == turn["game"]
            seed, moves = game["gameSeed"], game["record"]["moves"]
            for ply, seat in zip(turn["plies"], turn["players"]):
                if ply not in turn["openings"]:
                    row = probe(game["game"], moves, ply, seed_at(seed, ply), wire(moves[ply]))
                    yield dict(row, gameSeed=seed, seat=seat)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("runner", type=Path)
    options = parser.parse_args()
    print(check(options.directory, options.runner))
