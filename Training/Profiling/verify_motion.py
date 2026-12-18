import argparse
from collections import Counter, defaultdict
import json
from math import isfinite
from pathlib import Path


DESIGN = Path(__file__).resolve().parents[1] / "Results" / "E1" / "feedback.json"
VISUALS = {
    "board": {"unfold"},
    "candidate": {"leaders"},
    "place": {"settle"},
    "computer": {"settle"},
    "rival": {"settle"},
    "rank": {"row"},
    "playAgain": {"clear"},
    "win": {"crown", "accent-line"},
    "finish": {"accent-line"},
}
OUTPUTS = {"start", "replace"}
POLICIES = OUTPUTS | {"merged", "muted", "throttled"}


def verify_capture(path, scores, gains):
    events = [json.loads(line) for line in path.read_text().splitlines()]
    frames = defaultdict(set)
    for event in events:
        frames[event["frame"]].add(event["event"])
    if not events or not any("frame" in entries for entries in frames.values()):
        raise ValueError(f"{path} has no display samples")

    requests = Counter()
    triggered = Counter()
    paired = Counter()
    policies = Counter()
    last = {}
    active_gain = None
    for event in events:
        name = event["event"]
        if name in {"background", "foreground"}:
            last.clear()
        if "policy" not in event:
            continue
        frame = event["frame"]
        location = f"{path} frame {frame} {name}"
        pattern = event["pattern"]
        cells = len(pattern) - 1 if name == "place" else None
        score = scores.get((name, cells))
        if not score or pattern != score["pulses"] or event["motion"] != score["motion"]:
            raise ValueError(f"{location} has an unexpected pattern or motion")
        policy = event["policy"]
        gain = event["gain"]
        if policy not in POLICIES or gain not in gains or (gain == 0 and policy != "muted"):
            raise ValueError(f"{location} has an invalid output state")
        if not isfinite(event["time"]) or not 0 <= event["dispatchMS"] < float("inf"):
            raise ValueError(f"{location} has an invalid timestamp or dispatch duration")
        if gain != active_gain:
            active_gain = gain
            last.clear()
        requests[name] += 1
        policies[policy] += 1
        if policy not in OUTPUTS:
            continue

        if name in last:
            gap = 1000 * (event["time"] - last[name])
            if gap < score["minimumMS"] - 1:
                raise ValueError(f"{location} repeated after {gap:.2f} ms")
        last[name] = event["time"]
        triggered[name] += 1
        if name in VISUALS:
            if not VISUALS[name].intersection(frames[frame]):
                raise ValueError(f"{location} has no matching motion on this display frame")
            paired[name] += 1
    return requests, triggered, paired, policies


def main():
    parser = argparse.ArgumentParser(description="Verify completed Kado Debug motion traces.")
    parser.add_argument("files", type=Path, nargs="+")
    parser.add_argument("--design", type=Path, default=DESIGN)
    parser.add_argument("--require-all", action="store_true")
    args = parser.parse_args()
    design = json.loads(args.design.read_text())
    scores = {(s["name"], s.get("cells")): s for s in design["haptics"]}
    gains = set(design["gains"].values())
    totals = {key: Counter() for key in ("requests", "triggered", "paired", "policies")}
    paths = sorted({path.resolve() for path in args.files})
    for path in paths:
        verified = verify_capture(path, scores, gains)
        for total, batch in zip(totals.values(), verified, strict=True):
            total.update(batch)
    missing = sorted({name for name, _ in scores} - set(totals["triggered"]))
    if args.require_all and missing:
        raise ValueError(f"Unobserved cues {missing}")
    print(json.dumps(dict(captures=len(paths), missing=missing, **totals), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
