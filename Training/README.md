# On-device policy and value experiments

The Swift package supplies the teachers, a board encoder shared by export and inference, and an independent four-seat arena. The Python environment is for offline training and conversion on Apple silicon. The app has no Python or PyTorch dependency.

The steps below reproduce the first checkpoint used by levels 25–27. The [long-think study](Results/LONG_THINK.md) covers the second checkpoint and its level-28 policy. The [shuffled-seat study](Results/SEATING.md) documents the tables for the 28-level app.

## Offline engine

The [Rust workspace](Engine/README.md) replays the Swift teachers and produces the same policy/value and ownership files. Use `engine.py` to drive batched Float32 inference from PyTorch on MPS, CPU or CUDA. Add `--encode` during generation to write aligned root visits as `KADOVS01`. The standalone export of an old JSONL file can recover selected moves but has no tree statistics.

`train.py` accepts the original flags. Add `--initial <checkpoint>` for a warm start and `--visits <visits.bin>` for soft policy targets. It chooses CUDA with BF16 autocast if available and otherwise uses MPS. Both paths keep the board, context, policy, four margins and ownership contract. Core AI conversion stays on the Mac.

See the [measured comparisons and reproduction commands](Results/ENGINE.md) and [allowlisted RunPod build and local smoke test](RunPod/README.md). A Pod launch and any new strength experiments require separate approval.

## Reproduce a run

Use Xcode 27 with the iOS and macOS 27 SDKs, a Mac with MPS, and uv. Start at the package root. Use fresh output paths for a new run. The exporter refuses to overwrite an existing file. The binary validator checks occupancy, progress, inventory, labels, score conservation and the legal shortlist for every row. Allow about 8 GB for the training records, labels and Python environment in addition to Swift build products.

```sh
swift build -c release --product KadoTraining -j 4
mkdir -p Training/runs
.build/release/KadoTraining selfplay 16384 271225 Training/runs/teachers.jsonl
.build/release/KadoTraining encode Training/runs/teachers.jsonl Training/runs/positions.bin
.build/release/KadoTraining ownership Training/runs/teachers.jsonl Training/runs/owners.bin
cd Training
uv sync --frozen --python 3.12.13
uv run --frozen python check.py runs/positions.bin runs/owners.bin
uv run --frozen python -u train.py runs/positions.bin runs/kado.pt --owners runs/owners.bin --width 48 --blocks 4 --epochs 10 --batch 512 --lr 0.003 --seed 271226
uv run --frozen python -u convert.py runs/kado.pt runs/positions.bin runs/teachers.jsonl runs/Kado.aimodel runs/Reference.json
USE_OS_COREAI=1 uv run --frozen python -u verify.py runs/kado.pt runs/positions.bin runs/Kado.aimodel
xcrun coreai-build inspect runs/Kado.aimodel
```

For a verified replacement, install the asset and the corresponding reference together, then return to the package root.

```sh
cp -R runs/Kado.aimodel/ ../Sources/KadoNeural/Kado.aimodel/
uv run --frozen python simulator.py runs/kado.pt ../Sources/KadoNeural/Kado.aimodel ../Sources/KadoNeural/SimulatorParameters.swift
cp runs/Reference.json ../Tests/KadoNeuralTests/Reference.json
cd ..
swift build
swift test
swift test -c release
```

The seeds, seat rotations, sample order, split and dependencies are fixed. The training exporter uses the search levels’ fixed rollout counts without a wall-clock interruption. Device arithmetic, scheduling during timed games and conversion timestamps can vary. Verify the exported model against the matching checkpoint.

## Representation and supervision

Each JSON line contains a game index, four teacher levels, a replayable record and official final scores. Every block of 32 games rotates eight lineups through the four seats. At most 12 tasks play games with serial decisions inside each game. Output order follows the game indices. Both encoders check the score after replay.

The last 1,024 games are held out for testing and the preceding 1,024 for validation. The other 14,336 games provide training data. Consecutive positions and the four rotations of each lineup stay together.

The board is rotated to put the mover in the lower left. The other players follow in turn order. There are six groups of four binary planes covering occupancy, open corners, forbidden squares and reach within one, two and four orthogonal steps. The 52 context entries per seat include 21 remaining pieces, 21 log-binned counts of legal placements, individual and total move progress, squares left, elimination, mobility and exclusive reach. A learned projection broadcasts this information across the board.

The policy scores a legal move by summing the outputs for its covered squares, newly blocked edges, new corners and piece. The network learns a correction to the territory prior. Its scale follows the phase and the teacher's rollout schedule. The 32 highest-priority legal candidates are selected before consulting the teacher's move. Only non-forced moves from levels 23 and 24 whose target is in that list contribute to policy loss. Other positions still contribute to value training.

Values predict each player's final score minus the four-seat mean in units of 12 points. A five-way spatial head learns final ownership of presently empty cells, including cells that stay empty. Expected territory contributes to the margin alongside the learned correction for remaining pieces and bonuses. Final ownership labels live in a separate file that is never an inference input. The objective combines margin MSE, move cross-entropy and ownership cross-entropy. The checkpoint with the best validation margin MSE plus 0.25 times policy cross-entropy is converted.

## Core AI

Conversion follows Apple's [installation guide](https://apple.github.io/coreai-torch/main/getting-started/installation.html) and [quickstart](https://apple.github.io/coreai-torch/main/getting-started/quickstart.html). The converter folds batch normalization into convolution weights and exports two static entry points, `main` for one board and `batch` for four. Both take Float32 `board` and `context` arrays and return 2,025 scalars per position, comprising three 20×20 policy maps, 21 piece logits, four scaled margins and two maps of final mover occupancy and vacancy probabilities. Partial batches repeat inputs and discard the extra rows.

`verify.py` compares the OS Core AI runtime with CPU PyTorch on 512 evenly spaced test positions and additionally checks the single-position function on 32. Swift Testing independently replays four held-out games and checks 16 recorded vectors under both default and CPU-only specialization, including a partial batch. The reference stores the original little-endian Float32 bytes as base64. The absolute tolerance in Swift is 0.0001.

Simulator SDKs without Core AI run an equivalent Accelerate BNNS graph. `simulator.py` locates each fused Float32 weight and bias by exact byte match against `main.mlirb`. It writes their offsets, shapes and the program SHA-256 to Swift. Regenerate this file together with the model and the test vectors after conversion. A mismatch prevents graph loading. The macOS tests run this graph alongside the two Core AI specializations. The iPhone archive includes both published models and excludes the simulator graph and its indices.

## Strength and cost

`forecast` uses priors and leaf values without terminal rollouts. `immediate8` and `immediate16` score up to eight or sixteen placements, then run a smaller rollout tournament. `reply8` and `reply16` combine values after placement and after the intervening replies. `capture` favours cells the model expects the mover to occupy. `defend` accounts for the mover's predicted losses along newly blocked edges and rewards occupying squares opponents are likely to claim. All variants share the unopposed solver, cancellation checks and the same 185 ms safety cutoff as level 24 inside the 350 ms Mac limit. A new inference needs 110 ms of remaining headroom. The session stops waiting for replies and stops rollouts with 95 ms in reserve. If a later batch cannot run, the search keeps the last completed evaluation. Requests run in a bounded task group owned by the session. A move can stop waiting for an in-flight framework call, and any late result is discarded. The session joins its workers on shutdown.

Each simultaneous worker needs exclusive use of its Core AI functions until the output has been copied. On the development Mac, sending overlapping requests through the same default-specialized function sometimes changed the output for an identical input. The arena now prewarms independent function pairs. The app uses one pair per model. The pool lends a pair to each evaluation and queues any excess requests. A test compares overlapping requests for distinct boards with the serial reference tensors for both pool sizes.

The experimental ratings are fitted with Bradley–Terry against the 24 fixed search-only ratings. The three closest search anchors supply opponents in the new games. Each mixed table includes the level-24 champion, level 22 or 23 and two candidates. A separate challenge rotates one candidate against three level-24 seats. Ties count for half a point. Direct gaps use 400 times the base-10 log of the odds. Uncertainty is clustered by game. The arena uses up to four concurrent games to limit inference queueing. The experiment commands never write the product rating table.

Warm inference and whole decisions are measured separately from launch specialization. For the phone estimate take four times the larger observed maximum over default and CPU-only decisions. This allows for reduced sustained CPU performance and memory bandwidth on an A14-class phone, including fallback away from accelerators. No physical phone was available to verify this estimate.

## Reproduce the evaluation

Run from the package root. Use the Release executable after copying the exported asset. Keep the timing run separate from training and self-play. The rating run plays 48 rounds of seven lineups with four seat rotations, for 1,344 games. Select the highest mixed-table rating before running the independent head-to-head test.

```sh
swift build -c release --product KadoCalibration -j 4
.build/release/KadoCalibration neural benchmark 6 260403 24 forecast immediate8 immediate16 reply8 reply16 capture defend
.build/release/KadoCalibration neural rate 48 271229
.build/release/KadoCalibration neural duel 256 271230 reply16
.build/release/KadoCalibration neural table 64 271232 23 24 immediate16 reply16
.build/release/KadoCalibration benchmark 6 260403
.build/release/KadoCalibration duel 16 271231
.build/release/KadoCalibration duel 256 271233
```

The [adoption report](Results/README.md) records the selected presets, both challenges and the device estimate. The [training metrics and hashes](Results/training.json) include the per-epoch validation results, selected checkpoint, held-out outcomes, and parity errors. The input bytes use little-endian numbers. The recorded game file is reproducible independently of the number of workers. The ten-epoch run used Python 3.12.13, PyTorch 2.13.0, coreai-torch 0.4.4 and coreai-core 1.0.0. The Swift builds used Xcode 27.3 RC and macOS 27.0.1 on an Apple M5 Max.

## iOS size probe

Run `uv run --frozen python size.py --baseline 02dd243` from this directory. The revision is the search-only package before this experiment. The script reads just the package sources and tests from that commit into a temporary directory. It cross-builds both variations for arm64 iOS 27 and links the same small Swift client with and without the neural player, using Release optimisation and dead stripping. It adds the entire resource bundle to the executable delta and checks the model bytes against the source. This estimates the incremental size without editing the app or requiring its signing identity. A store archive can differ because of signing, thinning and compression.
