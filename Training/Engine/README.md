# Kado offline engine

Run the commands below from the repository root. Rust 1.91.1 or newer builds all three crates. The Python process loads the native library in place and owns the PyTorch model. Training on a Pod needs neither a Swift toolchain nor Apple frameworks.

```sh
cargo build --release --locked --manifest-path Training/Engine/Cargo.toml
cargo test --release --locked --manifest-path Training/Engine/Cargo.toml -- --test-threads=4
E=Training/Engine/target/release/kado-engine
D=Training/runs/x1
P=Training/.venv/bin/python
mkdir -p "$D"
"$E" legacy 32 271225 "$D/legacy-small.jsonl" 2
"$E" replay "$D/legacy-small.jsonl"
"$E" encode "$D/legacy-small.jsonl" "$D/small"
"$P" Training/check.py "$D/small/positions.bin" "$D/small/owners.bin"
```

Set `CARGO_TARGET_DIR` to an absolute path to use an alternate build directory. The native library follows that variable. Use `--library` for a specific file. `legacy` reproduces the historical 21–24 lineup. `search` alternates 23 and 24. Outputs use exclusive creation to catch accidental reuse.

## Rules and search

Each bitboard stores three 20-bit rows per 64-bit lane, a guard bit between rows and an empty eighth lane. Precompute every rotation, reflection and origin once. Index candidates by open corner and blocked direction. A per-piece range skips used shapes, and each overlap check reads at most three lanes. Blocking the already visited corners prevents duplicate moves without reordering tied candidates.

The encoder rotates the current player to the lower left, then visits the next three seats in turn order. Each cell packs 24 planes. The six groups of four describe occupancy, open corners, forbidden cells and reach at distances one, two and four. The context holds four blocks of 52 Float32 values with inventory, log-scaled placement counts and progress. The policy has 1,221 map and piece entries followed by four margins. The model retains its ownership head, which contributes to margins. Only these first 1,225 values have to return to Rust.

`mixed` rotates 27 and 28 with two models. `selfplay` uses the second tier's policy with one checkpoint in all seats. `arena` seats the challenger once per game against three copies of the incumbent, sharing a seed within a complete rotation. The assignments file records model indices in blue, yellow, red, green order. Every four games use a new seed. The internal selection uses challenger pairwise points with half credit for equal scores. The existing fixed-anchor calibration remains a separate step.

For future comparisons with separately measured phone times, `--stages` sets the three visit increments of the incumbent or self-play model. `--challenger-stages` controls only the challenger. A multiplier scales these increments for teacher generation. Mixed mode keeps the two published stage schedules.

The first two placements for each seat use the network prior. The forest starts from up to 16 proposals. At each interior node the moving seat maximizes its own backed-up margin plus exploration, using up to ten policy actions. Each root starts with one evaluation. Stages add 6, 10 and 18 visits at 27 or 10, 20 and 40 at 28, retaining at most 16, 8 and 4 roots. With 16 initial actions this gives 264 or 496 evaluations before the final tournament. Eight or fewer remaining pieces switch to reply evaluation and rollouts. Forced moves and the unopposed solver need no network call.

## Batching

The scheduler polls one search future per active game to its next network request. It gathers requests by model, game and leaf index, then splits them at the batch limit. Responses return to the same slots in that order. Only after all slots have their responses can the next round start. This keeps both random streams and tensor shapes independent of the Rayon worker count. Vary workers independently of `--inflight` and `--batch`. Changing the device, library versions or batch shape can change floating-point results. Self-play always uses Float32 with TF32 disabled.

```sh
"$P" Training/engine.py mixed "$D/mixed" "$D/checkpoints/level27.pt" "$D/checkpoints/level28.pt" --games 4 --seed 34002 --workers 4 --inflight 4 --batch 64 --device mps --encode
"$E" replay "$D/mixed/teachers.jsonl"
"$P" Training/check.py "$D/mixed/positions.bin" "$D/mixed/owners.bin"
```

For two groups at a time use `--overlap`. Keep the same `--inflight` width for each group. A bounded channel lets the CPU advance one group while PyTorch scores the other. It never mixes two groups into a tensor. This mode accepts up to ten Rayon workers to reserve two threads for the inference backend.

The native callback borrows a contiguous input matrix of 608 four-byte words per row. The first 400 are cell bits and the last 208 are Float32 context. It writes a contiguous row of 1,225 Float32 outputs per input before returning. Neither side retains borrowed pointers. Non-finite output, a callback failure or a wrong-size Python result aborts the job. The `profile` Cargo feature counts exclusive search phases, including the per-request latency of queued inference. The process-wide callback time is recorded separately and counts shared work once.

## Files

| File | Header | Payload |
| --- | --- | --- |
| `teachers.jsonl` | None | One game per line, contiguous zero-based game index, levels, four-corner record and four official final scores |
| `positions.bin` | `KADOPV01` | Existing 4,364-byte rows from `dataset.record` |
| `owners.bin` | `KADOEND1` | 400 relative seat labels per position, with 4 for empty |
| `visits.bin` | `KADOVS01` | 32 little-endian UInt32 counts per position, 128 bytes per row |
| `seats.jsonl` | None | Four zero-based model indices for each arena game |

Visits refer to the original territory shortlist in the corresponding policy row. Include the initial visit and all visits to roots eliminated by successive halving. Padding is zero. Rows without tree work are all zero and train against a valid recorded choice. The standalone `encode` command cannot recover visits from moves. Use `--encode` during generation to preserve them.

## Independent Swift checks

`diff` consumes `KADXPOS1`. Each board gives a turn byte (4 at terminal), a pass mask, four signed score bytes, and the chosen UInt32 move or all ones at terminal. Each of the four legal lists starts with a UInt16 count and includes every move in enumeration order. The row ends with the packed features, using blue's perspective for terminal boards. All integers and Float32s are little-endian. A move packs the 0–399 origin into bits 0–8, orientation into 9–11 and piece above bit 11.

`tape` consumes `KADXNET1` from the profiling driver. Each decision has a level byte, UInt64 seed, recorded move, expected decision and payload length in bytes. The last three fields are UInt32. The payload interleaves features and the first 1,225 values of each Swift prediction. Replay compares every input before consuming the prediction, then checks the number of evaluations and the selected move. The board advances along the recorded game. This isolates search parity from backend arithmetic.
