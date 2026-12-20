import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from verify_level_game import stats


def sha(data):
    return hashlib.sha256(data).hexdigest()


def version(revision):
    def resolve(identifier):
        return subprocess.check_output(["git", "rev-parse", identifier], text=True).strip()
    return dict(commit=resolve(revision), rules=resolve(revision+":Sources/KadoRules"),
                opponents=resolve(revision+":Sources/KadoAI"), neural=resolve(revision+":Sources/KadoNeural"))


def earlier(source, reference, replay):
    expected = sha(source.read_bytes())
    assert expected == "a1169f133049dbd9a75ca929c79c304519f9e3b29b291618fda76bb2f8c230d2"
    streams = [hashlib.sha256(), hashlib.sha256()]
    levels = Counter()
    games = set()
    for index in range(0, 50400, 1680):
        name = f"{index:06d}/decisions.jsonl"
        before = (reference / name).read_bytes()
        after = (replay / name).read_bytes()
        assert before == after
        streams[0].update(before)
        streams[1].update(after)
        rows = after.splitlines()
        assert len(rows) == 1680
        for row in map(json.loads, rows):
            levels[row["level"]] += 1
            games.add(row["game"])
            assert row["move"] == row["territory"]["move"] == row["reference"]["move"]
    assert levels == {i: 1800 for i in range(1, 29)}
    assert streams[0].hexdigest() == "35b93d66b853e4d06c37b0654c037c8252c983607de6f45c774528ddef8937bd"
    return dict(reference=version("46cb1fd"), corpus_sha256=expected, games_sampled=len(games),
                decisions=sum(levels.values()), analyses=2*sum(levels.values()), per_level=dict(levels),
                baseline_sha256=streams[0].hexdigest(), candidate_sha256=streams[1].hexdigest(),
                differing_bytes=0)


def spatial(probes, results, level):
    reference = (probes / f"{level}.jsonl").read_bytes()
    inputs = list(map(json.loads, reference.splitlines()))
    output = list(map(json.loads, results.read_bytes().splitlines()))
    assert len(inputs) == len(output) == {29: 1182, 30: 2088}[level]
    for expected, observed in zip(inputs, output):
        assert all(expected[k] == observed[k] for k in ["game", "ply", "seed"])
        assert expected["expected"] == observed["move"]
        assert 0 < observed["milliseconds"] < 10000
    counts = Counter(x["seat"] for x in output)
    if level == 30:
        assert counts == {i: 522 for i in range(4)}
    def choices(rows, action):
        return sha("".join(f"{x['game']} {x['ply']} {x['seed']} {x[action]}\n" for x in rows).encode())
    return dict(reference="9ab422eb" if level == 29 else "76027981", visits=512 if level == 29 else 4096,
                route="CPU" if level == 29 else "k6Route8", probes_sha256=sha(reference),
                expected_sha256=choices(inputs, "expected"), observed_sha256=choices(output, "move"),
                positions=len(inputs), games=len({x["game"] for x in inputs}), matches=len(output),
                seats=dict(sorted(counts.items())), caps=0, fallbacks=0,
                milliseconds=stats(x["milliseconds"] for x in output),
                reports=sum(x["reports"] for x in output))


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("revision")
    parser.add_argument("corpus", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument("legacy", type=Path)
    parser.add_argument("probes", type=Path)
    parser.add_argument("results29", type=Path)
    parser.add_argument("results30", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    data = dict(candidate=version(args.revision),
                legacy=earlier(args.corpus, args.reference, args.legacy),
                level29=spatial(args.probes, args.results29, 29),
                level30=spatial(args.probes, args.results30, 30))
    args.output.write_text(json.dumps(data, indent=2)+"\n")
