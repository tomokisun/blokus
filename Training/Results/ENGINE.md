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
