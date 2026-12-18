# Offline training engine

## Measurement protocol

The reference is commit `38ebda0601edb4fff5ee35b1d75334348a62dde7`. Both binaries use a separate copy of the package with the original rules, evaluator, search and model assets. One measures throughput. Its companion emits signpost intervals and counts nested time once. The timed interval includes the actual game loop and task scheduling. Model specialization, initial placement table construction and writing the result are outside it. A resumed sample includes rebuilding its game state.

```sh
X="$PWD/Training/runs/x1"
mkdir -p "$X/tmp"
export TMPDIR="$X/tmp"
python3 Training/Profiling/prepare.py "$X" original
python3 Training/Profiling/quiet.py "$X" original
```

The runner checks the one-minute load average before launch and throughout each invocation. It discards interrupted work at or above 4, reduces chunk length and resumes from the previous completed chunk. The per-run JSON and timestamped log contain the actual load samples. Process CPU uses 100% per core. The GPU counter is device-wide utilization sampled via IORegistry and can include other clients. Queue wait is a subset of inference. Unattributed decision time includes tree traversal, backup, ordering and control flow.

The search sweep seats levels 23 and 24 alternately across 24 games. Both the CPU and default Core AI sweeps use four games alternating levels 27 and 28. The historical refinement recipe uses different teachers, including an intermediate checkpoint. The comparison uses the published levels. Seed 38101 selects the worker count by positions per second, then seed 38102 measures throughput and the exclusive phase breakdown independently.

## Fixed decision corpus

The first 2,752 mixed level 21–24 games from the 271225 campaign form the corpus. The input JSONL SHA-256 is `553464e05a47e8f4ba7a72d9f1e83ce57a06e66fd5aafd8bb8bc099f5857f555`. For each successive position, cycle through levels 1–28 and draw the seed from a single stream starting at 38105. Record the chosen move, check legality, run both analysers on that move, then advance by the historical move to keep the same positions available to every build. Save nanosecond timings separately. Sorted-key JSON includes the development spread and optional forecast fields.

The reference contains 50,400 decisions, 1,800 per level, and 100,800 analyses. The concatenated SHA-256 is `35b93d66b853e4d06c37b0654c037c8252c983607de6f45c774528ddef8937bd`. The first 1,680 decisions also matched on the instrumented build with serial replies. The [per-level profile](Engine/device-phases-original.json) is a diagnostic CPU-only sample under shared load. Signposts and serial execution affect the fractions. Use the paired Release measurements for speed comparisons.

```sh
python3 Training/Profiling/replay.py "$X/original/.build/release/KadoTraining" "$X/corpus.jsonl" "$X/before"
"$X/original-meter/.build/release/KadoTraining" decisions 0 1680 38105 cpu "$X/corpus.jsonl" "$X/profile-before"
cmp "$X/profile-before/decisions.jsonl" "$X/before/000000/decisions.jsonl"
python3 Training/Profiling/phases.py "$X/profile-before/phases.csv"
```
