import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from release_probes import h30, panel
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


def spatial(requests, results, level, cohort):
    reference = requests.read_bytes()
    inputs = list(map(json.loads, reference.splitlines()))
    output = list(map(json.loads, results.read_bytes().splitlines()))
    assert len(inputs) == len(output) == {"standard": 1182, "first": 4560, "cpu": 1152, "prefix": 1024}[cohort]
    for expected, observed in zip(inputs, output):
        assert all(expected[k] == observed[k] for k in ["game", "ply", "seed"])
        assert expected["expected"] == observed["move"]
        assert 0 < observed["milliseconds"] < 10000
    counts = Counter(x["seat"] for x in output)
    if cohort in ("first", "cpu"):
        assert all(q["seat"] == q["ply"] < 4 for q in output)
        expected_counts = [1172, 1172, 1172, 1044] if cohort == "first" else [288] * 4
        assert counts == dict(enumerate(expected_counts))
        selected = panel("cpu" if cohort == "cpu" else "default")
        actual = {(q["game"], q["ply"]): (q["seed"], q["move"]) for q in output}
        assert selected.items() <= actual.items()
    if cohort == "prefix":
        assert Counter(item["ply"] for item in output) == dict(enumerate([1, 58, 249, 692, 6, 6, 6, 6]))
    def choices(rows, action):
        return sha("".join(f"{x['game']} {x['ply']} {x['seed']} {x[action]}\n" for x in rows).encode())
    return dict(reference="9ab422eb" if level == 29 else h30, visits=512 if level == 29 else 4096,
                route="CPU" if level == 29 or cohort == "cpu" else "k6Route8", probes_sha256=sha(reference),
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
    parser.add_argument("prefixes", type=Path)
    parser.add_argument("checked", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    data = dict(candidate=version(args.revision),
                legacy=earlier(args.corpus, args.reference, args.legacy),
                level29=spatial(args.probes/"29.jsonl", args.checked/"29.jsonl", 29, "standard"),
                level30=spatial(args.probes/"30.jsonl", args.checked/"30.jsonl", 30, "first"),
                cpu=spatial(args.probes/"30-cpu.jsonl", args.checked/"30-cpu.jsonl", 30, "cpu"),
                prefixes=spatial(args.prefixes, args.checked/"prefix.jsonl", 30, "prefix"))
    args.output.write_text(json.dumps(data, indent=2)+"\n")
