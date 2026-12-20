import argparse
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import statistics

from release_probes import probe, seed_at, wire


def digest(data):
    return hashlib.sha256(data).hexdigest()


def stats(values):
    samples = sorted(values)
    return dict(n=len(samples), median=round(statistics.median(samples), 3),
                p95=round(samples[math.ceil(.95 * len(samples)) - 1], 3), maximum=round(max(samples), 3))


def summary(trace, save, probes=None):
    entries = [json.loads(line) for line in trace.read_bytes().splitlines()]
    match = json.loads(save.read_bytes())["match"]
    assert match["finish"]["resigned"] is False
    assert all(match["table"][role] == 30 for role in ("rival", "firstOther", "secondOther"))
    record = match["record"]
    moves = record["moves"]
    turn_index = {seed_at(match["seed"], ply): ply for ply in range(len(moves))}
    human = ["blue", "yellow", "red", "green"][record["human"]]
    assert record["human"] == match["table"]["seating"]["human"]
    assert [x["detail"] for x in entries if x["event"] == "screen"] == ["home", "game", "result"]
    assert sum(x["event"] == "settle" for x in entries) == len(moves)
    start = active = inferred = None
    progress = []
    memory = []
    turns = []
    reports = []
    frames = []
    requests = []

    for entry in entries:
        event, detail, now = entry["event"], entry.get("detail", ""), entry["time"]
        if event == "memory":
            memory.append(list(map(int, detail.split())))
        if event == "frame" and start and inferred is None and "intervalMS" in entry:
            frames.append(entry["intervalMS"])
        if event == "search":
            assert start is None
            start = now
            active, level, seat = detail.split()
            assert level == "30" and seat != human
            ply = turn_index[int(active)]
            assert 0 <= ply < len(moves) and (not turns or ply > turns[-1]["ply"])
            request = probe(0, moves, ply, int(active), wire(moves[ply]))
            requests.append(dict(request, gameSeed=match["seed"]))
            progress = []
        if event == "searchReport":
            seed, level, fraction, *candidates = detail.split()
            assert seed == active and level == "30" and 1 <= len(candidates) <= 3
            assert 0 <= float(fraction) <= 1
            if progress:
                assert float(fraction) >= progress[-1][1]
                reports.append(1000 * (now - progress[-1][0]))
            progress.append((now, float(fraction)))
        if event == "inference":
            assert start is not None and inferred is None
            inferred = now
            fields = dict(item.split("=") for item in detail.split()[1:])
            assert fields["level"] == "30" and fields["seed"] == active
            assert fields["capped"] == fields["fallback"] == "false"
            visits = int(fields["visits"])
            assert visits in (0, 4096)
            assert int(fields["created"]) == int(fields["released"]) == int(visits != 0)
            compute = float(fields["compute"])
            assert compute < 10000 and (compute < 250 or progress)
        if event == "landed":
            seed, level, elapsed = detail.split()
            assert inferred is not None and seed == active and level == "30"
            assert float(elapsed) >= compute
            turns.append(dict(ply=ply, player=seat, visits=visits, rows=int(fields["evaluated"]),
                              compute_ms=round(compute, 3), land_ms=round(float(elapsed), 3),
                              reports=len(progress), released=int(fields["released"])))
            start = active = inferred = None
    assert start is None and len(turns) + sum(x["event"] == "place" for x in entries) == len(moves)
    assert len(memory) >= len(turns) and all(len(row) == 4 for row in memory)
    peaks = list(map(max, zip(*memory)))
    assert 0 < peaks[0] <= peaks[1] and 0 < peaks[2] <= peaks[3]
    def sample(row):
        return dict(zip(("resident", "peak_resident", "footprint", "peak_footprint"), row))
    if probes:
        probes.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in requests))
    return dict(trace_sha256=digest(trace.read_bytes()),
                record_sha256=digest(json.dumps(record, sort_keys=True).encode()),
                moves=len(moves), human=human, human_moves=len(moves)-len(turns),
                opponents=Counter(item["player"] for item in turns),
                peak_resident_bytes=peaks[1], peak_footprint_bytes=peaks[3],
                first_sample_bytes=sample(memory[0]), last_sample_bytes=sample(memory[-1]),
                samples=len(memory), released_trees=sum(t["released"] for t in turns),
                caps=0, fallbacks=0, reports=sum(t["reports"] for t in turns),
                compute_ms=stats(t["compute_ms"] for t in turns),
                landing_ms=stats(t["land_ms"] for t in turns),
                report_gap_ms=stats(reports), search_frame_ms=stats(frames), turns=turns)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("trace", type=Path)
    parser.add_argument("save", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--probes", type=Path)
    args = parser.parse_args()
    result = summary(args.trace, args.save, args.probes)
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print({key: value for key, value in result.items() if key != "turns"})
