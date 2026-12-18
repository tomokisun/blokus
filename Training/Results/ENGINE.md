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

## Isolated engine stages

The [six single-worker pairs](Engine/components.json) use 4,705 decisions from the same 64 games. One minute load ranged from 25.65 to 29.82. The mean block loads were 27.32 for Swift and 27.73 for Rust. The table gives cumulative wall and process CPU seconds, followed by median ratios and full ranges. For rows that exercise the CPU directly, use these timings in preference to extrapolating from the fine-grained signposts.

| Work per block | Swift wall / CPU s | Rust wall / CPU s | Wall ratio | CPU ratio |
| --- | ---: | ---: | ---: | ---: |
| Generate current moves 16 times | 1.859 / 1.667 | 0.856 / 0.826 | 2.10 (1.97–2.51) | 2.02 (1.82–2.24) |
| Evaluate every move three times | 2.330 / 1.788 | 1.777 / 1.393 | 1.37 (0.70–1.95) | 1.27 (1.15–1.55) |
| Run one seeded playout every 12th decision | 2.483 / 1.682 | 1.648 / 1.203 | 1.46 (1.20–1.98) | 1.43 (1.26–1.47) |
| Encode the boards four times | 4.205 / 2.869 | 1.318 / 0.982 | 3.36 (2.52–3.94) | 2.79 (2.70–3.31) |

Preparation and the initial legal lists are outside the timer. Each pair has identical work checksums. Playout and encoding times here include the legal move generation they invoke. These standalone costs overlap, so do not sum them. The Mac uses ARM NEON for reach and population counts. The Linux x86-64 build uses portable fixed-width integer operations.

## Rules, records and independent tree checks

The [Rust workspace](../Engine/README.md) uses compact corner buckets with per-piece ranges and three-lane overlap masks. One process drives many independent searches through a synchronous PyTorch callback. The callback gets packed cells and context, then returns policy and margin values. A separate model-specific queue preserves game and leaf order. Optional double buffering overlaps an independent group of games with inference. The full ownership head remains part of the network and contributes to margins.

The mixed corpus contains **202,783 nonterminal positions** plus 2,752 terminal positions. It includes 27,062 decisions with at most five pieces left and 13,175 after a pass. For each board the independent Swift exporter supplies the next player, pass mask, all four scores, every seat's ordered legal list and every byte of the mover's 24 planes and 208 context floats. Terminal features use blue. All 194,663,048 listed moves, scores and features matched. Both legacy binary files were identical under `cmp` and the existing Python checker passed.

[Historical replay](Engine/legacy-replay.json) regenerated all 16,384 games and 1,207,257 placements in the original search campaign. The JSONL, policy/value rows and ownership labels all reproduced the three SHA-256 digests archived in [training.json](training.json). The independent replay command checks legality, completion and each seat's official score. The two checked-in reference files also contain eight complete games, 587 actions, 595 boards and 595,056 legal list entries. They passed the same differential check. Four of those games belong to the search campaign.

The [second campaign](Engine/neural-replay.json) reproduced 4,096 games and 301,747 placements using CPU-only teachers and seed 271111. The current recorder writes a human colour. Omitting only this added field from the all-blue records reproduced the historical JSONL digest. The two binary hashes matched without normalization.

The [validation record](Engine/validation.json) includes the fixture and result digests. On two recorded games, supplying the original Core AI outputs to Rust reproduced every one of 34,769 evaluation inputs in order and all 75 decisions per tier. Running MPS independently also matched all 150 decisions against Core AI. This test fixes the search inputs and seeds, so a disagreement cannot contaminate the following position.

| Full tree on a fixed corpus of 16 games | Level 27 | Level 28 |
| --- | ---: | ---: |
| MPS Float16 against Float32 | 583/593 (98.31%) | 588/593 (99.16%) |
| MPS BFloat16 against Float32 | 561/593 (94.60%) | 571/593 (96.29%) |

The 99% gate is per tier. **Self-play stays Float32**, including on CUDA with TF32 disabled. These measurements concern the final move after search. Reduced precision is restricted to the fixed-position diagnostic and CUDA training. With one and four workers, four games produced the same 295 decisions, 69,214 network evaluations and byte-identical game, policy/value, ownership and visit files. The separate overlap test matched all four files across eight games, 593 moves, 138,418 evaluations and 8,207 batches using one sequential worker versus four overlapping workers. Device, checkpoints, PyTorch build and cohort size were held fixed.

### Reproduction

Use empty destination paths. The commands assume macOS arm64 with the macOS 27 SDK. `X` is the profiling directory above. The Cargo target directory can be anywhere inside this worktree. The Linux link check uses a second, isolated compiler and verified Debian packages. It does not launch the linked program.

```sh
T="$PWD/Training"
P="$T/.venv/bin/python"
export CARGO_TARGET_DIR="$X/cargo-target" CARGO_BUILD_JOBS=2 CARGO_INCREMENTAL=0
export UV_CACHE_DIR="$X/uv-cache" OMP_NUM_THREADS=2 VECLIB_MAXIMUM_THREADS=2
(cd Training && uv sync --frozen --python 3.12.13)
M="$T/Engine/Cargo.toml"
cargo test --manifest-path "$M" --locked --workspace --all-features -- --test-threads=1
cargo test --manifest-path "$M" --locked --release --workspace --all-features -- --test-threads=1
cargo fmt --manifest-path "$M" --all --check
cargo clippy --manifest-path "$M" --locked --workspace --all-targets --all-features -- -D warnings
cargo build --manifest-path "$M" --release --locked --features profile
cp "$CARGO_TARGET_DIR/release/libkado_pipeline.dylib" "$X/libmeter.dylib"
cargo build --manifest-path "$M" --release --locked
E="$CARGO_TARGET_DIR/release/kado-engine"
python3 Training/Profiling/linux.py "$X/rebuilt-linux"
swift build -c release --product KadoTraining -j 4
S="$PWD/.build/release/KadoTraining"
"$E" legacy 16384 271225 "$X/legacy.jsonl" 2
"$P" Training/replay.py search "$X/legacy.jsonl" --engine "$E" --encode
head -n 2752 "$X/legacy.jsonl" > "$X/corpus.jsonl"
python3 Training/Profiling/prepare.py "$X/profiling" stages
python3 Training/Profiling/stages.py "$X" "$CARGO_TARGET_DIR/release/stages"
"$S" differential "$X/corpus.jsonl" "$X/corpus.kadx"
"$E" diff "$X/corpus.kadx"
"$E" encode "$X/corpus.jsonl" "$X/corpus-encoded"
"$S" encode "$X/corpus.jsonl" "$X/corpus-pv.bin"
"$S" ownership "$X/corpus.jsonl" "$X/corpus-end.bin"
cmp "$X/corpus-encoded/positions.bin" "$X/corpus-pv.bin"
cmp "$X/corpus-encoded/owners.bin" "$X/corpus-end.bin"
"$P" Training/check.py "$X/corpus-encoded/positions.bin" "$X/corpus-encoded/owners.bin"
python3 Training/Profiling/fixtures.py "$X/fixtures.jsonl"
"$S" differential "$X/fixtures.jsonl" "$X/fixtures.kadx"
"$E" diff "$X/fixtures.kadx"
"$P" Training/recover.py "$X/checkpoints" --engine "$E"
head -n 2 "$X/corpus.jsonl" > "$X/pair.jsonl"
head -n 16 "$X/corpus.jsonl" > "$X/precision.jsonl"
"$X/profiling/original/.build/release/KadoTraining" tape "$X/pair.jsonl" "$X/tree.kadx"
"$E" tape "$X/tree.kadx"
A="$X/checkpoints/level27.pt"
B="$X/checkpoints/level28.pt"
"$P" Training/precision.py "$X/precision.jsonl" "$A" "$B" "$X/precision" --workers 2 --reduced float16 bfloat16
python3 Training/Profiling/compare_tape.py "$X/tree.kadx" "$X/precision/float32/moves.jsonl"
for workers in 1 4
do
  "$P" Training/engine.py mixed "$X/mixed-$workers" "$A" "$B" --device mps --games 4 --seed 34002 --workers "$workers" --batch 64 --inflight 4 --encode
done
"$P" Training/engine.py mixed "$X/double-1" "$A" "$B" --device mps --games 8 --seed 34002 --workers 1 --batch 64 --inflight 4 --encode
"$P" Training/engine.py mixed "$X/double-4" "$A" "$B" --device mps --games 8 --seed 34002 --workers 4 --batch 64 --inflight 4 --encode --overlap
for name in teachers.jsonl positions.bin owners.bin visits.bin
do
  cmp "$X/mixed-1/$name" "$X/mixed-4/$name"
  cmp "$X/double-1/$name" "$X/double-4/$name"
done
```

## Fixed decision corpus

The optimized Swift generator skips used pieces through contiguous candidate ranges. Scoring operates directly on occupied masks. The final version removes an experimental second footprint table that increased scoring cost. The encoder counts moves in fixed storage, iterates set bits through four precomputed screen maps and streams policy indices in their original order. Stable shortlists retain the earlier option on ties. Both Core AI and Accelerate expand the same binary cells 16 at a time. No public level, app API, model, offset, rating or skill-estimation parameter changed.

The first 2,752 mixed level 21–24 games from the 271225 campaign form the corpus. The input JSONL SHA-256 is `553464e05a47e8f4ba7a72d9f1e83ce57a06e66fd5aafd8bb8bc099f5857f555`. For each successive position, cycle through levels 1–28 and draw the seed from a single stream starting at 38105. Record the chosen move, check legality, run both analysers on that move, then advance by the historical move to keep the same positions available to every build. Save nanosecond timings separately. Sorted-key JSON includes the development spread and optional forecast fields.

The [full bit-exact comparison](Engine/decision-replay.json) matched every byte in all 30 blocks. It contains 50,400 decisions, 1,800 per level, and 100,800 analyses. The concatenated SHA-256 is `35b93d66b853e4d06c37b0654c037c8252c983607de6f45c774528ddef8937bd`. The first 1,680 decisions also matched on the instrumented build with serial replies. The [per-level profile](Engine/device-phases-original.json) is a diagnostic CPU-only sample under shared load. Signposts and serial execution affect the fractions. The [optimized profile](Engine/device-phases-optimized.json) uses the same cases. Use the paired Release measurements for speed comparisons.

```sh
python3 Training/Profiling/replay.py "$X/profiling/original/.build/release/KadoTraining" "$X/corpus.jsonl" "$X/before"
"$X/profiling/original-meter/.build/release/KadoTraining" decisions 0 1680 38105 cpu "$X/corpus.jsonl" "$X/profile-before"
cmp "$X/profile-before/decisions.jsonl" "$X/before/000000/decisions.jsonl"
python3 Training/Profiling/phases.py "$X/profile-before/phases.csv"
python3 Training/Profiling/prepare.py "$X/profiling" optimized
O="$X/profiling/optimized/.build/release/KadoTraining"
python3 Training/Profiling/replay.py "$O" "$X/corpus.jsonl" "$X/after" --reference "$X/before"
"$X/profiling/optimized-meter/.build/release/KadoTraining" decisions 0 1680 38105 cpu "$X/corpus.jsonl" "$X/profile-after"
cmp "$X/profile-after/decisions.jsonl" "$X/before/000000/decisions.jsonl"
python3 Training/Profiling/phases.py "$X/profile-after/phases.csv"
python3 Training/Profiling/device.py "$X/profiling/original/.build/release/KadoTraining" "$O" "$X/corpus.jsonl" "$X/device"
```

### Release timing by level

[Device blocks](Engine/device.json) use seed 38111 and the same 1,680 decisions within each block. Each of six paired blocks runs once per build on each specialization. All 20,160 decisions and both analysis results per build matched. A level contributes 60 decisions to each of 12 pairs, 720 timings per build. The analyser rows cover all 20,160 decisions each. The reference is always the same pinned Swift build.

The ratio is the median before/after wall-time ratio across the 12 pairs. The interval shows every pair's range. The two time columns are arithmetic means per call across both backends. The phone columns multiply the higher of the two Mac measurements by four, separately for each statistic. That allowance covers an older CPU and the possibility of CPU inference. No physical phone was measured. The runs allow the full deterministic analysis, so long-tail analysis times can exceed the live cut-off.

| Specialization | Build | Move wall s | Move CPU s | Load minimum / mean of block means / maximum |
| --- | --- | ---: | ---: | --- |
| CPU only | Before | 134.98 | 95.73 | 12.60 / 182.61 / 402.65 |
| CPU only | After | 117.54 | 85.32 | 17.22 / 208.19 / 406.16 |
| Default | Before | 148.84 | 84.50 | 14.45 / 230.30 / 428.86 |
| Default | After | 118.48 | 69.02 | 13.35 / 226.78 / 422.03 |

Every level has a positive median improvement on each specialization and lower mean process CPU. **Levels 11 and 21 have slower arithmetic mean wall times** under contention. For example, the slowest optimized level 21 sample took 37.39 ms wall and 1.38 ms CPU. The level 2 high ratio includes a 22.61 ms reference decision using just 0.049 ms CPU. No high-load stalls were removed.

| Level | Paired wall ratio, median (range) | Wall ms before → after | CPU ms before → after | Phone ms after, median / p95 / max |
| --- | ---: | ---: | ---: | ---: |
| 1 | 1.44 (0.80–2.36) | 0.0186 → 0.0128 | 0.0184 → 0.0124 | 0.0382 / 0.104 / 2.075 |
| 2 | 1.28 (0.82–39.81) | 0.0423 → 0.0085 | 0.0110 → 0.0089 | 0.0281 / 0.0728 / 0.420 |
| 3 | 1.35 (0.46–1.83) | 0.0124 → 0.0102 | 0.0127 → 0.0100 | 0.0335 / 0.0855 / 2.515 |
| 4 | 1.29 (0.71–3.32) | 0.0173 → 0.0123 | 0.0139 → 0.0115 | 0.0405 / 0.0982 / 1.775 |
| 5 | 1.26 (0.64–5.95) | 0.0215 → 0.0125 | 0.0148 → 0.0123 | 0.0438 / 0.108 / 1.117 |
| 6 | 1.24 (0.96–1.43) | 0.0149 → 0.0121 | 0.0153 → 0.0125 | 0.0447 / 0.107 / 0.689 |
| 7 | 1.19 (0.64–1.35) | 0.0156 → 0.0142 | 0.0159 → 0.0133 | 0.0488 / 0.116 / 2.164 |
| 8 | 1.22 (0.78–1.54) | 0.0163 → 0.0138 | 0.0167 → 0.0138 | 0.0519 / 0.123 / 0.821 |
| 9 | 1.33 (0.62–5.37) | 0.0225 → 0.0143 | 0.0176 → 0.0144 | 0.0556 / 0.123 / 1.462 |
| 10 | 1.24 (0.78–1.84) | 0.0190 → 0.0149 | 0.0177 → 0.0146 | 0.0517 / 0.127 / 1.510 |
| 11 | 1.29 (0.13–2.73) | 0.0243 → 0.0267 | 0.0184 → 0.0153 | 0.0566 / 0.138 / 33.03 |
| 12 | 1.23 (0.77–5.22) | 0.0288 → 0.0174 | 0.0194 → 0.0157 | 0.0590 / 0.144 / 3.860 |
| 13 | 1.24 (0.48–1.88) | 0.0200 → 0.0173 | 0.0196 → 0.0157 | 0.0517 / 0.142 / 6.039 |
| 14 | 1.24 (0.95–1.48) | 0.0228 → 0.0188 | 0.0229 → 0.0188 | 0.0532 / 0.212 / 0.788 |
| 15 | 1.29 (1.06–7.05) | 0.0349 → 0.0193 | 0.0241 → 0.0193 | 0.0558 / 0.203 / 1.229 |
| 16 | 1.27 (0.75–1.74) | 0.0877 → 0.0724 | 0.0830 → 0.0663 | 0.130 / 1.136 / 6.866 |
| 17 | 1.32 (0.13–4.46) | 0.208 → 0.187 | 0.129 → 0.103 | 0.284 / 1.229 / 213.72 |
| 18 | 1.32 (0.80–7.54) | 0.369 → 0.205 | 0.234 → 0.185 | 0.518 / 2.313 / 16.07 |
| 19 | 1.40 (0.80–1.86) | 0.584 → 0.425 | 0.533 → 0.378 | 1.387 / 3.829 / 25.20 |
| 20 | 1.26 (0.52–2.84) | 2.240 → 1.823 | 6.130 → 4.239 | 3.318 / 29.04 / 330.28 |
| 21 | 1.44 (0.24–2.16) | 0.226 → 0.244 | 0.212 → 0.147 | 0.242 / 3.165 / 149.55 |
| 22 | 1.40 (0.83–2.01) | 0.520 → 0.410 | 0.445 → 0.319 | 0.300 / 7.486 / 99.07 |
| 23 | 1.37 (1.00–2.08) | 2.771 → 1.961 | 2.075 → 1.559 | 1.009 / 38.46 / 188.98 |
| 24 | 1.36 (0.74–2.58) | 14.95 → 10.89 | 10.21 → 7.627 | 26.02 / 169.55 / 886.69 |
| 25 | 1.11 (0.65–2.30) | 12.85 → 11.13 | 7.768 → 6.643 | 35.65 / 131.40 / 582.50 |
| 26 | 1.12 (0.69–1.74) | 20.58 → 16.98 | 12.30 → 10.57 | 57.46 / 221.50 / 787.07 |
| 27 | 1.15 (0.59–1.66) | 120.06 → 103.64 | 76.65 → 66.20 | 422.76 / 1104.46 / 4914.91 |
| 28 | 1.15 (0.61–1.68) | 218.41 → 179.60 | 133.30 → 116.11 | 754.42 / 2064.76 / 6442.34 |
| Reference analysis | 1.40 (0.80–2.33) | 1.679 → 1.173 | 1.199 → 0.884 | 0.884 / 22.13 / 847.85 |
| Territory analysis | 1.23 (0.86–2.09) | 0.240 → 0.186 | 0.185 → 0.152 | 0.111 / 4.414 / 246.33 |

Level 28 after optimization measured 170.68 / 516.19 / 1,610.59 ms on CPU and 188.60 / 450.07 / 1,047.17 ms on default specialization (median / p95 / maximum). The conservative estimate is 0.754 / 2.065 / 6.442 s.

## Phone gate and handoff

X1 contains **zero production generations, zero size comparisons and zero new levels**. There are no new Elo estimates or confidence intervals. The current anchors remain 2,421 at 27 and 2,508 at 28. Both 48-channel, four-block networks still have 238,545 parameters each. The assets are unchanged at 976,070 and 976,072 bytes. The [iOS 27 arm64 Release probe](Engine/ios-size.txt) measured 841,528 bytes of executable plus 1,952,793 bundle bytes versus 345,968 bytes for the search-only executable. Growth is **2,448,353 bytes**. This is a linked probe built with `python3 Training/size.py --baseline 02dd243`. Store signing and thinning are outside its scope. No new model assets enter the app in this track.

After approval, compare widths and depths at matched estimated phone time using converted Core AI assets. For a future level, require a median of at most 1.5 seconds and a bound of at most 10 seconds including concurrent load. Each asset must stay within 4 MB and combined app growth within 15 MB. Test each finalist in 1,024 seat-rotated games through KadoCalibration, hold all existing ratings fixed in the Bradley–Terry fit and require at least +50 Elo with a 95% lower bound strictly above +25. Stop at the first failure. Add qualifying profiles only above 28 with their reference vectors and simulator parameters.

The PM owns any subsequent ceiling retune. Recheck normal and relief lineups from the first newly affected nearest-level boundary through the new cap, with balanced human colours, randomized rival seats and held-out rotations. Target about 30% first and 60% top two in normal games, and about 40% first in relief games. Check rival strength where a stronger seat exists and report the capped case separately. Keep the blue welcome case as a control. The [current shuffled-seat study](SEATING.md) is the reference.
