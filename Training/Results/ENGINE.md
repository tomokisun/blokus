# Offline training engine

**The new engine reproduced all moves in the matched games.** Median throughput improved 2.14× for the 23/24 teachers and 1.63× for the 27/28 teachers. The optimized Swift paths matched 50,400 seeded decisions and both analysers. The ladder stays at 28. No GPU was rented. See the [commit inventory](Engine/commits.md).

The expanded check covered 1,267,756 distinct active inputs. Of the historical games, 20,484 were verified and 2,044 were unavailable. See [archive coverage](#reproduce-historical-records) for the missing checkpoint and the two failed restoration attempts. The offline pipeline itself is ready for a separate launch decision. The [ledger](Engine/runpod-ledger.md) is empty and the [cost model](#cost-per-approved-generation) is a projection.

## Matched measurements

The Mac was an 18-core M5 Max running macOS 27.0.1, Xcode 27.3 (27C47), Swift 6.4.4 and Rust 1.95.0. The reference is `38ebda0601edb4fff5ee35b1d75334348a62dde7`. The profiling driver extracts the Swift package sources directly from that commit. Each throughput run uses a warmed Release executable. A second build emits signposts and counts nested time once. The timed interval covers playing the games, including task scheduling. Specialization, placement table construction and writing game records are outside the interval. CPU time is process-wide, so four occupied cores can consume four CPU seconds per wall second. GPU readings come from IORegistry for the entire machine. They include unrelated clients, even for CPU-only runs.

The absolute sweep started when the one-minute load was below 12. When a lighter window appeared we repeated the capacity and paired checks on the same Mac. Samples retain the one-minute load throughout the timed work, including subsequent busy intervals. No run is discarded for load. Each matched pair uses the same seed, games, worker count and visit schedules. The order reverses every other pair. There are two sets of six pairs per teacher pipeline. Ratios divide candidate positions per wall second by reference positions per wall second. The tables give the median of the paired ratios and the full minimum to maximum range. CPU ratios use CPU seconds per position. All times, digests, worker counts and load readings are recorded with their respective measurements.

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

## Rust versus pinned Swift

**Every one of the 960 paired games reproduced the same moves, 71,004 in total.** The [combined measurements](Engine/combined-pairs.json) retain the first six pairs and the six [additional pairs](Engine/repeat-pairs.json) on new seeds. The [first series](Engine/final-pairs.json) also includes separate instrumented repeats. Ratios below summarize all 12 uninstrumented block pairs per pipeline. Aggregate rates weight long-running blocks more heavily, so dividing those rates need not give the median ratio.

| Teachers | Workers per implementation | Matched games / positions | Wall speed ratio | CPU-time ratio |
| --- | ---: | ---: | ---: | ---: |
| 23/24 | 12 | 576 / 42,751 | **2.14** (1.54–2.44) | 2.14 (2.08–2.26) |
| 27/28 | 4 | 384 / 28,253 | **1.63** (0.96–2.11) | 3.73 (3.23–4.22) |

| Work and implementation | Positions/s | Games/h | Wall s | CPU s | CPU % | GPU % | Load min / mean / max |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 23/24 Swift | 1,534.94 | 74,451 | 27.85 | 290.38 | 1,042.6 | 23.09 | 11.44 / 71.04 / 180.57 |
| 23/24 Rust | 3,225.62 | 156,456 | 13.25 | 134.73 | 1,016.5 | 21.75 | 12.20 / 70.62 / 169.15 |
| 27/28 Swift default | 41.35 | 2,023 | 683.22 | 2,132.94 | 312.2 | 28.59 | 7.14 / 49.41 / 198.64 |
| 27/28 Rust MPS | 63.87 | 3,125 | 442.33 | 570.17 | 128.9 | 63.68 | 9.18 / 70.54 / 318.26 |

The first series gave 2.12× (1.54–2.44) and 1.53× (0.96–2.11). When the load eased the second gave 2.14× (2.09–2.25) and 1.66× (1.61–1.86), respectively. The additional tree blocks averaged loads of 10.05 for Swift and 10.20 for Rust.

The tree comparison runs 32 identical games per block with four game workers on both sides. Rust coalesces requests from two groups of 16. PyTorch is limited to two host threads and the normal CPU search scheduler never exceeds 12 workers. [Batch-size selection](Engine/batches.json) used an independent seed and four configurations. The best observed wall throughput used overlapping groups of 16 and a 128-position batch limit. One of the 12 tree pairs was slower in Rust. Its Swift block ran at load 17.08 and its Rust block at 100.17.

### Interpreting the tree profile

In the six instrumented pairs from the first tree series, the median share of decision time spent in inference, including queued requests, was 69.03% for Swift and 96.08% for Rust. Queueing alone accounted for 0.70% and 62.01%. The Rust clock starts when the game yields a request and ends when its result is returned. It measures the time waiting for other games to reach the batch boundary and for the earlier batches to run. The Swift clock starts before dispatch to the inference session. Summing simultaneous waits overstates the time the device spent computing. Across the six corresponding uninstrumented Rust blocks the callback ran for 231.80 s covering 3,320,075 leaf and root evaluations in 52,278 batches.

| Per-decision instrumented time, including wait | Swift median ms | Rust median ms | Median ratio (range) |
| --- | ---: | ---: | ---: |
| Inference requests | 92.58 | 430.31 | 0.21 (0.15–0.29) |
| Tree bookkeeping and control | 3.18 | 0.84 | 3.64 (2.93–4.39) |

Batching improves games per hour while increasing the time a single game waits. The Rust scheduler is for offline play. The app retains its one-decision Swift path. The raw report also shows the effect of allocating each run's wall time in proportion to instrumented phase shares. These estimates depend on concurrency and instrumentation. Use the measured single-worker costs below for generation, evaluation, rollouts and encoding.

### Absolute checks

The [worker sweep](Engine/rust-workers.json) found the highest Rust rates at 12 workers for search and 8 for the policy tree. Every worker count within each group produced the same records. The following [additional measurements](Engine/absolute.json) launched with one-minute loads below 12. The CPU-only run coincided with a separate MPS precision check. They describe capacity and do not enter the paired ratios.

| Work | Workers | Positions/s | Games/h | Wall s | CPU s | CPU % | GPU % | Load min / mean / max |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Swift 27/28 CPU | 4 | 34.85 | 1,693 | 25.51 | 99.78 | 391.1 | 53.74 | 11.25 / 11.75 / 12.53 |
| Swift 27/28 default | 4 | 45.83 | 2,227 | 19.40 | 62.54 | 322.4 | 40.56 | 11.49 / 11.89 / 12.33 |
| Rust 23/24 | 12 | 3,746.72 | 183,513 | 0.47 | 5.13 | 1,089.0 | 7.50 | 11.66 / 11.66 / 11.66 |
| Rust 27/28 MPS | 8 | 95.54 | 4,684 | 24.60 | 46.45 | 188.9 | 66.76 | 10.41 / 10.83 / 11.21 |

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

The [full differential check](Engine/coverage.json) passed **1,532,167 boards across 20,516 games**, including 1,511,651 decisions and 20,516 terminal boards. It includes every available historical teacher game and 32 new games alternating the published 27 and 28. There were 201,624 decisions with at most five pieces left and 98,380 after a pass. The number of distinct nonterminal inputs was **1,267,756** even after removing repeated openings. This count hashes the turn, pass mask, scores, packed cells and context. It excludes the selected move and legal lists.

For each board Swift supplies the next player, pass mask, all four scores, every seat's ordered legal list and every byte of the mover's 24 planes and 208 context floats. Terminal features use blue. Rust independently generated and compared **1,467,934,174 legal moves** in their original order. No mismatch occurred. The full check uses temporary groups of 1,024 games, renumbering only the per-file ordinal.

On the fixed 2,752-game subset the optimized Swift exporter also exactly reproduced the pinned oracle's SHA-256. Both legacy training files covering its 202,783 nonterminal positions were byte-identical under `cmp` and the existing Python checker passed. This subset is included in the totals.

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
python3 Training/Profiling/device.py "$X/profiling/original/.build/release/KadoTraining" "$O" "$X/corpus.jsonl" "$X/device-extra" --seed 38112
python3 Training/Profiling/combine.py "$X/device" "$X/device-extra" > "$X/device-all.json"
```

### Release timing by level

Each series ran six alternating paired blocks of 1,680 decisions on each specialization. The [first series](Engine/device.json) used seed 38111 at one-minute loads of 12.60–428.86. The [second series](Engine/device-extra.json) used seed 38112 at 7.25–10.64. Both used the same two executable hashes and input corpus. The [pooled result](Engine/device-all.json) includes all 24 pairs. All 40,320 choices and both analyses per build matched across the two series. A level contributes 60 decisions per pair, 1,440 timings per build. The analyser rows cover all 40,320 decisions each.

The ratio is the median before/after wall-time ratio across the 24 pairs. The interval is the full observed range. The two time columns are arithmetic means per call across both backends. The phone columns multiply the higher Mac figure from the two specializations by four, separately for each statistic. That allowance covers an older CPU and the possibility of CPU inference. No physical phone was measured. The runs allow the full deterministic analysis, so long-tail analysis times can exceed the live cut-off.

| Specialization | Build | Move wall s | Move CPU s | Load minimum / mean of block means / maximum |
| --- | --- | ---: | ---: | --- |
| CPU only | Before | 199.73 | 162.28 | 7.44 / 95.60 / 402.65 |
| CPU only | After | 172.69 | 141.79 | 7.35 / 108.31 / 406.16 |
| Default | Before | 216.49 | 136.84 | 7.59 / 119.36 / 428.86 |
| Default | After | 172.59 | 110.40 | 7.25 / 117.64 / 422.03 |

All 28 levels improved in median paired speed, mean wall time and mean CPU time when pooled. The median of the 28 level ratios was **1.28×**. Contention matters. Levels 11 and 21 had slower mean wall time in the first series alone. The largest optimized level 21 sample took 37.39 ms wall and 1.38 ms CPU. The high level 2 ratio includes a 22.61 ms reference decision that used 0.049 ms CPU. No stalls were removed.

| Level | Paired wall ratio, median (range) | Wall ms before → after | CPU ms before → after | Phone ms after, median / p95 / max |
| --- | ---: | ---: | ---: | ---: |
| 1 | 1.59 (0.80–2.36) | 0.0154 → 0.0102 | 0.0156 → 0.0103 | 0.0320 / 0.0837 / 2.075 |
| 2 | 1.31 (0.82–39.81) | 0.0244 → 0.0067 | 0.0091 → 0.0072 | 0.0225 / 0.0600 / 0.420 |
| 3 | 1.30 (0.46–1.83) | 0.0102 → 0.0082 | 0.0105 → 0.0083 | 0.0278 / 0.0717 / 2.515 |
| 4 | 1.29 (0.71–3.32) | 0.0132 → 0.0096 | 0.0117 → 0.0095 | 0.0343 / 0.0863 / 1.775 |
| 5 | 1.27 (0.64–5.95) | 0.0158 → 0.0102 | 0.0126 → 0.0103 | 0.0390 / 0.0892 / 1.117 |
| 6 | 1.24 (0.96–1.43) | 0.0127 → 0.0103 | 0.0132 → 0.0107 | 0.0412 / 0.0965 / 0.689 |
| 7 | 1.25 (0.64–1.35) | 0.0133 → 0.0115 | 0.0137 → 0.0112 | 0.0427 / 0.102 / 2.164 |
| 8 | 1.24 (0.78–1.54) | 0.0140 → 0.0115 | 0.0145 → 0.0117 | 0.0462 / 0.110 / 0.821 |
| 9 | 1.30 (0.62–5.37) | 0.0176 → 0.0121 | 0.0153 → 0.0124 | 0.0472 / 0.113 / 1.462 |
| 10 | 1.26 (0.78–1.84) | 0.0158 → 0.0124 | 0.0153 → 0.0124 | 0.0470 / 0.116 / 1.510 |
| 11 | 1.26 (0.13–2.73) | 0.0188 → 0.0187 | 0.0160 → 0.0131 | 0.0476 / 0.122 / 33.03 |
| 12 | 1.26 (0.77–5.22) | 0.0213 → 0.0140 | 0.0167 → 0.0134 | 0.0475 / 0.127 / 3.860 |
| 13 | 1.28 (0.48–1.88) | 0.0170 → 0.0142 | 0.0170 → 0.0136 | 0.0466 / 0.132 / 6.039 |
| 14 | 1.26 (0.95–1.48) | 0.0201 → 0.0162 | 0.0202 → 0.0164 | 0.0472 / 0.177 / 0.788 |
| 15 | 1.30 (1.06–7.05) | 0.0264 → 0.0167 | 0.0211 → 0.0168 | 0.0497 / 0.180 / 1.229 |
| 16 | 1.27 (0.75–1.74) | 0.0729 → 0.0592 | 0.0707 → 0.0562 | 0.102 / 0.944 / 6.866 |
| 17 | 1.30 (0.13–4.46) | 0.157 → 0.134 | 0.117 → 0.0924 | 0.243 / 1.101 / 213.72 |
| 18 | 1.30 (0.80–7.54) | 0.280 → 0.176 | 0.211 → 0.166 | 0.448 / 1.984 / 16.07 |
| 19 | 1.43 (0.80–1.86) | 0.512 → 0.366 | 0.485 → 0.342 | 1.253 / 3.277 / 25.20 |
| 20 | 1.46 (0.52–2.84) | 1.686 → 1.291 | 5.934 → 4.034 | 2.141 / 15.84 / 330.28 |
| 21 | 1.47 (0.24–2.16) | 0.199 → 0.180 | 0.192 → 0.131 | 0.213 / 2.446 / 149.55 |
| 22 | 1.46 (0.83–2.01) | 0.444 → 0.328 | 0.405 → 0.282 | 0.264 / 6.084 / 99.07 |
| 23 | 1.40 (1.00–2.08) | 2.234 → 1.582 | 1.879 → 1.377 | 0.921 / 29.54 / 188.98 |
| 24 | 1.40 (0.74–2.58) | 11.69 → 8.445 | 9.282 → 6.791 | 23.47 / 102.95 / 886.69 |
| 25 | 1.20 (0.65–2.30) | 9.819 → 8.414 | 6.641 → 5.581 | 29.44 / 78.97 / 582.50 |
| 26 | 1.18 (0.69–1.74) | 15.58 → 12.89 | 10.37 → 8.768 | 46.47 / 121.70 / 787.07 |
| 27 | 1.18 (0.59–1.66) | 88.55 → 75.41 | 63.11 → 53.68 | 271.44 / 891.44 / 4914.91 |
| 28 | 1.16 (0.61–1.68) | 157.56 → 130.32 | 108.81 → 93.66 | 501.70 / 1577.84 / 6442.34 |
| Reference analysis | 1.44 (0.80–2.33) | 1.331 → 0.926 | 1.086 → 0.779 | 0.777 / 17.46 / 847.85 |
| Territory analysis | 1.26 (0.86–2.09) | 0.194 → 0.151 | 0.167 → 0.134 | 0.0960 / 3.675 / 246.33 |

Level 28 after optimization measured 125.42 / 379.95 / 1,610.59 ms on CPU and 110.20 / 394.46 / 1,047.17 ms on default specialization (median / p95 / maximum). The pooled conservative estimate is **0.502 / 1.578 / 6.442 s**. The separate higher-load run's median was 0.754 s, compared with 0.482 s in the lower-load run. The largest observed decision across both runs supplies the bound.

## Reproduce the matched runs

Use the environment and freshly created output paths above. Keep one suite active at a time. `blocks.py` needs macOS IORegistry. The Rust CLI accepts an alternate target directory, but the Python benchmark also expects the separately saved profiling library at `$X/libmeter.dylib`.

```sh
"$P" Training/Profiling/batching.py "$X" tune
"$P" Training/Profiling/pairs.py "$X" rust --search-only --stages
"$P" Training/Profiling/pairs.py "$X" scale
"$P" Training/Profiling/batching.py "$X" compare
python3 Training/Profiling/summary.py "$X" final
"$P" Training/Profiling/confirm.py "$X"
```

Two earlier comparisons are retained to show which changes earned a retest. Use a separate fresh `X` and the same pinned Swift executables for each. To reproduce an earlier implementation inside the current worktree, extract only its training sources with `git archive "$revision" Training | tar -xf - -C "$destination"` into an empty scratch directory. Build the selected workspace and profiling library with the Cargo commands above and run its profiling scripts. The second comparison used revision `c41ea19` with the `batching.py` tuning and comparison commands above. For [the initial single-group run](Engine/initial-pairs.json), use the training sources from `ff1e9e7` and `pairs.py "$X" rust --stages`. Its 27/28 wall-time ratio was 0.98 (0.59–2.49), despite a 2.95 CPU-time ratio. The first run used 12 games per block. After reducing padding, avoiding copies of unused maps, and choosing a batching policy independently, the [32-game pairs before ARM specialization](Engine/batched-pairs.json) reached 1.85 (1.05–2.53). These are each comparisons against the pinned Swift teachers. The games per block and host load changed, so the difference between these ratios cannot be attributed solely to the batching changes.

The additional absolute checks can be repeated after preparing the two executables. They run without polling for a particular load. Each output directory must be fresh.

```sh
PYTHONPATH=Training/Profiling "$P" - "$X" <<'PY'
from blocks import block
from pathlib import Path
import sys
root = Path(sys.argv[1])
block(root, "additional-cpu", "cpu", 4, 12, 38102)
block(root, "additional-default", "default", 4, 12, 38102)
block(root, "additional-search", "search", 12, 24, 38102, build="rust", lanes=24, batch=128)
block(root, "additional-mixed", "mixed", 8, 32, 38101, build="rust", lanes=16, batch=128, overlap=True)
block(root, "additional-forecast", "selfplay", 6, 64, 38104, build="rust", lanes=64, batch=256, encode=True)
PY
```

### Reproduce historical records

The working tree started without the ignored teacher runs. The seed and hash tables let us distinguish the old games from new games that happen to have similar scores. The neural-teacher replay deliberately uses the pinned CPU-only Swift model.

```sh
H="$X/historical"
mkdir -p "$H"
BASE="$X/profiling/original/.build/release/KadoTraining"
"$BASE" neural 4096 271111 "$H/neural.jsonl"
"$P" Training/replay.py neural "$H/neural.jsonl" --engine "$E" --encode
"$E" replay "$X/legacy.jsonl" "$H/neural.jsonl"
"$P" Training/Profiling/corpus.py "$X" "$S" "$E" "$X/blocks/scale-mixed-4-rust/teachers.jsonl"
```

The archived tree campaign contained 2,048 games with the intermediate network. Only the four games at indices 1920–1923 were available in the checked-in refined reference. They account for 297 moves and passed the differential test including official terminal scores. In total the two complete campaigns and these four more games cover **20,484 games / 1,509,301 moves**. The other 2,044 tree games could not be verified. The first four search fixtures are duplicates and are counted only once.

Neither the old tree JSONL nor the intermediate `Refined.aimodel` was in this worktree. The reachable model history had three program digests. None matched the intermediate network. [Two attempts to reproduce the archived supervised training](Engine/historical-recovery.json) used exactly the archived inputs, revision `a0458a3` and seed 271226 on MPS. Initial losses agreed between attempts, then diverged by step 20. First-epoch policy NLLs were 1.1183095 and 1.1183085 versus 1.1197480 in the archive. Neither matched, so both were stopped at this check. No approximate model was counted as the old teacher.

For the historical recovery check, use a fresh directory per attempt. An archived-validation mismatch returns a nonzero status. The second phase requires an exact original checkpoint.

```sh
"$E" encode "$X/legacy.jsonl" "$H/first"
"$E" encode "$H/neural.jsonl" "$H/deep"
"$P" Training/Profiling/restore_weights.py "$X" first
"$P" Training/Profiling/restore_weights.py "$X" deep
```

With an authentic archive, verify the JSONL directly. If only the original intermediate model is available, first use `"$BASE" trees 2048 271123 "$H/trees.jsonl" "$H/deep/Refined.aimodel"`. Its expected program digest is in [refinement.json](refinement.json). The full check is `"$P" Training/replay.py tree "$H/trees.jsonl" --engine "$E" --encode`.

### Validation commands

```sh
swift build -j 2
swift build -c release -j 2
swift test --no-parallel -j 2
swift test --no-parallel -j 2 -c release
(cd Training && .venv/bin/python -m unittest test_gate test_refine test_engine)
python3 Training/Profiling/test_summary.py
python3 Training/size.py --baseline 02dd243
```

The working tree used about 13 GB for the training directory and Swift build products at final verification. The largest transient full export added about 5.9 GB and was removed before the next export. The total stayed under the 25 GB limit.

Swift passed 204 Debug and 211 Release tests. All 18 Python training and job tests and all five profiling and restoration tests passed. The Rust workspace passed 12 tests in both profiles, formatting and Clippy with warnings denied. The Linux x86-64 build also linked the executable and dynamic library, including the exported `kado_run` symbol. It was cross-linked from macOS. No Linux or CUDA execution is claimed.

## RunPod readiness

**Spend was USD 0.00. No Pod was created, started or resumed.** The [ledger and Pod check](Engine/runpod-ledger.md) record the read-only inventory. The [upload list](../RunPod/upload.txt) plus a verified, reserialized level-28 input produced a local context of [38 verified files](Engine/context.json), 1,133,863 bytes. No upload or registry push occurred. The [job instructions](../RunPod/README.md) cover mounting durable storage, changing the production plan after approval and checking deletion. The Pod supervisor removes the key from the child environment and attempts termination on normal completion, failure, timeout and catchable shutdown signals. Actual cloud termination is untested. A hard kill, failed host or loss of API access can defeat in-Pod cleanup.

The pinned Linux image uses the official [PyTorch 2.8.0 CUDA 12.8 cuDNN 9 runtime](https://hub.docker.com/v2/repositories/pytorch/pytorch/tags/2.8.0-cuda12.8-cudnn9-runtime), NumPy 2.2.6 and a Rust 1.91.1 build stage. The [Dockerfile](../RunPod/Dockerfile) pins both base digests. The standalone CPU and MPS recovery checks reproduced 32,400 recorded output scalars on 16 positions per checkpoint within tolerance. For 28 the maximum error was 3.37e−5 on CPU and 6.62e−6 on MPS. The ignored original PyTorch files were absent. The dry run used parameters recovered from the fused model. It preserves inference, freezes reconstructed normalization statistics and starts a fresh optimizer. An original unfused checkpoint is preferable for continuing training.

### Local smoke test

The [MPS smoke run](Engine/smoke.json) used the allowlisted sources and a freshly built library. It generated 12 games and 880 positions, checked the existing binary formats, trained for one epoch on root visits, margins and ownership, then played and replayed one four-game rotation. The split was 294 / 294 / 292 positions. The test challenger recorded 5 wins, 0 draws and 7 losses in 12 pairwise comparisons. No winner was promoted. A second invocation verified the saved teacher, candidate, surviving checkpoint, record, training targets and arena assignments, then skipped the completed directory.

The test candidate converted to a 976,063-byte Core AI asset. The maximum absolute differences against PyTorch were 8.23e−6 over 32 single inputs and 8.58e−6 over 512 batch inputs. The latter resampled the 292 test positions. The generated simulator parameter shapes and offsets were identical to the existing ones. The test asset remains outside the app.

```sh
C=$("$P" Training/RunPod/pack.py --checkpoint restored)
CARGO_TARGET_DIR="$X/pack-final" cargo build --release --locked --manifest-path "$C/Training/Engine/Cargo.toml"
CARGO_TARGET_DIR="$X/pack-final" cargo test --release --locked --manifest-path "$C/Training/Engine/Cargo.toml" -- --test-threads=1
for invocation in 1 2
do
  CARGO_TARGET_DIR="$X/pack-final" "$P" "$C/Training/RunPod/job.py" --dry-run --output "$X/smoke"
done
D="$X/smoke/g0000"
"$P" Training/convert.py "$D/candidate.pt" "$D/data/positions.bin" "$D/data/teachers.jsonl" "$X/Smoke.aimodel" "$X/reference.json"
"$P" Training/simulator.py "$D/candidate.pt" "$X/Smoke.aimodel" "$X/Parameters.swift"
USE_OS_COREAI=1 "$P" Training/verify.py "$D/candidate.pt" "$D/data/positions.bin" "$X/Smoke.aimodel"
```

### Cost per approved generation

The [lower-load input](Engine/low-load-input.json) measured 64 games at the published phone visit budget with six workers, 64 simultaneous games and a 256-position batch limit. It counted 4,723 decisions, 1,433,589 evaluations and 5,682 batches. [Load](Engine/low-load-block.json) averaged 9.85 (9.29–10.58). Search took 49.87 s wall and 83.98 s CPU, including 35.45 s of shared model callbacks. The rate was 94.71 positions/s. Export took 0.15 s. A [second measurement](Engine/forecast-input.json) of the identical games at mean load 15.55 took 60.77 s wall and 98.60 s CPU. Neither measurement ran teacher-strength iteration.

The [central projection and sensitivity cases](Engine/low-load-estimate.json) use [Secure Cloud quotes](Engine/prices.json), checked against [RunPod pricing](https://www.runpod.io/pricing). **RTX 4090 has the highest projected self-play per dollar.** These are estimates on a common six-worker allocation. They exclude separate storage, egress and tax. The USD 100 column counts complete generations from unrounded compute costs. GPU speed, host congestion and availability on an actual Pod are unknown.

| GPU | USD/h | Hours | USD/generation | Fast–slow USD | Teacher games/USD | Generations/USD 100 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| RTX 4090 | 0.89 | 1.54 | 1.37 | 0.80–2.66 | 1,703 | 73 |
| RTX 5090 | 1.39 | 1.37 | 1.90 | 1.14–3.69 | 1,233 | 52 |
| H100 SXM | 4.39 | 1.72 | 7.56 | 4.36–14.74 | 306 | 13 |

The [estimator](../RunPod/estimate.py) retains measured non-inference wall and export time, then replaces MPS callbacks with an arithmetic and dispatch estimate. It counts 143,118,592 floating-point operations per forward pass in the convolutions and dense layers. At 12% of each GPU's published FP32 peak plus 0.5 ms per batch, the base scenario scales the full search by four for 2,048 teachers, conservatively scaling even non-tree work. It adds 512 phone-budget arena games, a second dispatch allowance for two models, six training epochs with backward work estimated at twice forward cost, validation and 300 s of startup plus measured smoke overhead. It does not assume peak tensor-core speeds. The fast case uses 25% utilization, a 0.7× host-time factor and 0.25 ms per batch. The slow case uses 6%, 2× host time and 1 ms per batch. The range reflects those assumptions and has no statistical confidence level. Using the [busier Mac run](Engine/estimate.json) gives USD 1.46, 2.05 and 8.02 respectively, or 68, 48 and 12 complete generations.

```sh
runpodctl pod list --all -o json
runpodctl gpu list --include-unavailable -o json
"$P" Training/RunPod/estimate.py Training/Results/Engine/low-load-input.json Training/Results/Engine/smoke.json
"$P" Training/RunPod/estimate.py Training/Results/Engine/forecast-input.json Training/Results/Engine/smoke.json
```

## Phone gate and handoff

X1 contains **zero production generations, zero size comparisons and zero new levels**. There are no new Elo estimates or confidence intervals. The current anchors remain 2,421 at 27 and 2,508 at 28. Both 48-channel, four-block networks still have 238,545 parameters each. The assets are unchanged at 976,070 and 976,072 bytes. The [iOS 27 arm64 Release probe](Engine/ios-size.txt) measured 841,528 bytes of executable plus 1,952,793 bundle bytes versus 345,968 bytes for the search-only executable. Growth is **2,448,353 bytes**. This is a linked probe built with `python3 Training/size.py --baseline 02dd243`. Store signing and thinning are outside its scope. No new model assets enter the app in this track.

After approval, compare widths and depths at matched estimated phone time using converted Core AI assets. For a future level, require a median of at most 1.5 seconds and a bound of at most 10 seconds including concurrent load. Each asset must stay within 4 MB and combined app growth within 15 MB. Test each finalist in 1,024 seat-rotated games through KadoCalibration, hold all existing ratings fixed in the Bradley–Terry fit and require at least +50 Elo with a 95% lower bound strictly above +25. Stop at the first failure. Add qualifying profiles only above 28 with their reference vectors and simulator parameters.

The PM owns any subsequent ceiling retune. Recheck normal and relief lineups from the first newly affected nearest-level boundary through the new cap, with balanced human colours, randomized rival seats and held-out rotations. Target about 30% first and 60% top two in normal games, and about 40% first in relief games. Check rival strength where a stronger seat exists and report the capped case separately. Keep the blue welcome case as a control. The [current shuffled-seat study](SEATING.md) is the reference.
