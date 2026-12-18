# Offline training engine

## Matched measurements

The reference is `38ebda0601edb4fff5ee35b1d75334348a62dde7`. The profiling driver extracts the Swift package sources directly from that commit. Each throughput run uses a warmed Release executable. A second build emits signposts and counts nested time once. The timed interval covers playing the games, including task scheduling. Specialization, placement table construction and writing game records are outside the interval. CPU time is process-wide, so four occupied cores can consume four CPU seconds per wall second. GPU readings come from IORegistry for the entire machine. They include unrelated clients, even for CPU-only runs.

The new rule supersedes the original load cutoff. The absolute sweep started when load was below 12. Samples retain the one-minute load throughout the timed work, including subsequent busy intervals. No run is discarded for load. Six matched pairs use the same seeds, games, worker count and visit schedules within each pair. The order reverses every other pair. Ratios are candidate positions per wall second divided by reference positions per wall second. Report the median of the six ratios and the full minimum to maximum range. CPU ratios use CPU seconds per position. All times, digests, worker counts and load readings are recorded with their respective measurements.

## Published Swift teachers

[Worker sweep and confirmation](Engine/swift.json) use different seeds. The search group alternates 23/24 over 24 games and tries 1, 2, 3, 4, 6, 8 and 12 workers. Both Core AI specializations alternate the published 27/28 over 12 games each and try 1–4 workers, the session limit. This differs from the historical tree-training mixture that used an intermediate model. Seed 38101 chooses the highest measured throughput within each sweep. The following uninstrumented rows are from seed 38102.

| Teachers | Workers | Positions/s | Games/h | Wall s | CPU s | CPU % | GPU % | Load min / mean / max |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 23/24 | 12 | 1,474.04 | 72,198 | 1.197 | 12.447 | 1,040.1 | 0.0 | 10.50 / 10.50 / 10.50 |
| 27/28 CPU | 4 | 32.67 | 1,587 | 27.215 | 101.241 | 372.0 | 35.4 | 67.89 / 77.96 / 94.10 |
| 27/28 default | 4 | 34.64 | 1,683 | 25.666 | 73.937 | 288.1 | 72.7 | 19.65 / 20.89 / 21.90 |

### Signpost breakdown

These percentages describe accumulated decision time in the separately instrumented confirmation. The queue column is part of inference. The last exclusive category includes tree traversal, backup, ordering and other decision control. Every confirmation reproduced the uninstrumented moves. Frequent signposts and contention can distort these shares. For example, instrumentation took 18.50 CPU seconds for 23/24 versus 12.45 uninstrumented. Use uninstrumented blocks for total speed.

| Teachers | Generation | Territory and evaluation | Playouts | Encoding | Inference | Queue subset | Tree and control |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 23/24 | 14.58 | 23.30 | 61.87 | 0 | 0 | 0 | 0.25 |
| 27/28 CPU | 7.61 | 9.60 | 6.49 | 5.11 | 64.57 | 0.68 | 6.63 |
| 27/28 default | 9.19 | 12.25 | 5.01 | 4.57 | 67.13 | 0.59 | 1.85 |

```sh
X="$PWD/Training/runs/x1"
mkdir -p "$X/tmp"
export TMPDIR="$X/tmp"
python3 Training/Profiling/prepare.py "$X/profiling" original
python3 Training/Profiling/blocks.py "$X"
python3 Training/Profiling/summary.py "$X" swift
```

## Fixed decision corpus

The first 2,752 mixed level 21–24 games from the 271225 campaign form the corpus. The input JSONL SHA-256 is `553464e05a47e8f4ba7a72d9f1e83ce57a06e66fd5aafd8bb8bc099f5857f555`. For each successive position, cycle through levels 1–28 and draw the seed from a single stream starting at 38105. Record the chosen move, check legality, run both analysers on that move, then advance by the historical move to keep the same positions available to every build. Save nanosecond timings separately. Sorted-key JSON includes the development spread and optional forecast fields.

The reference contains 50,400 decisions, 1,800 per level, and 100,800 analyses. The concatenated SHA-256 is `35b93d66b853e4d06c37b0654c037c8252c983607de6f45c774528ddef8937bd`. The first 1,680 decisions also matched on the instrumented build with serial replies. The [per-level profile](Engine/device-phases-original.json) is a diagnostic CPU-only sample under shared load. Signposts and serial execution affect the fractions. Use the paired Release measurements for speed comparisons.

```sh
python3 Training/Profiling/replay.py "$X/profiling/original/.build/release/KadoTraining" "$X/corpus.jsonl" "$X/before"
"$X/profiling/original-meter/.build/release/KadoTraining" decisions 0 1680 38105 cpu "$X/corpus.jsonl" "$X/profile-before"
cmp "$X/profile-before/decisions.jsonl" "$X/before/000000/decisions.jsonl"
python3 Training/Profiling/phases.py "$X/profile-before/phases.csv"
```
