# Reproducing the first-move release checks

The release uses the first-turn policy nominated in `dc890b30`. All reference files are read from pinned Git objects. The package embeds no research code or saved games. Run these commands at the root of a clean checkout on an Apple silicon Mac with the macOS 27 SDK. Use a new working directory for a new binary.

## Reference inputs

The [X1 instructions](../F1/REPRODUCE.md#existing-decisions-and-move-analysis) produce `$D/corpus.jsonl`, `$D/before` and `$D/after`. Use the first section only. The older spatial and table checks describe the superseded build.

```sh
export PYTHONDONTWRITEBYTECODE=1 RAYON_NUM_THREADS=2 VECLIB_MAXIMUM_THREADS=1
python3 Training/Profiling/release_probes.py "$D/inputs" --prepare
```

The [probe generator](../../Profiling/release_probes.py) reconstructs the earlier CPU-only level 29 reference from 16 games with the Swift–Rust tape check. The level 30 references come from `355e3a1b`. Its recorded draws cover all 4,176 candidate seats and all 384 computer seats from the three-seat comparison. Before selecting any probe, the tool checks the graph, index, helper, games, draw traces and table files against their saved digests. It also verifies that the two independent 1,152-position panels specify the same actions and turn seeds.

## Public decisions and the independent sampler

```sh
swift build --product KadoCalibration -c release -j 4
swiftc -swift-version 6 -parse-as-library -O -j 1 \
  -package-name "$(basename "$PWD" | tr '-' '_')" -I .build/release \
  .build/release/KadoAI.o .build/release/KadoRules.o .build/release/KadoNeural.o \
  -target arm64-apple-macosx27.0 Training/Profiling/ReleaseReplay.swift -o "$D/ReleaseReplay"
cp -R .build/release/Kado_KadoNeural.bundle "$D/"
python3 Training/Profiling/opening_parity.py "$D/parity" --build
mkdir "$D/checked"
"$D/ReleaseReplay" 29 "$D/inputs/29.jsonl" > "$D/checked/29.jsonl"
"$D/ReleaseReplay" 30 "$D/inputs/30.jsonl" > "$D/checked/30.jsonl"
"$D/ReleaseReplay" 30 "$D/inputs/30-cpu.jsonl" --cpu > "$D/checked/30-cpu.jsonl"
"$D/ReleaseReplay" 30 "$D/parity/prefix.jsonl" > "$D/checked/prefix.jsonl"
python3 Training/Profiling/release_summary.py HEAD "$D/corpus.jsonl" "$D/before" "$D/after" \
  "$D/inputs" "$D/parity/prefix.jsonl" "$D/checked" "$D/replay.json"
```

[Opening parity](../../Profiling/opening_parity.py) uses the archived H30 Rust driver and compiles the installed Swift helper. Both consume exactly the same ordered children, visit counts and binary64 values. Each game seed advances once per placement. The candidate seat's first turn uses a separate draw stream and all later turns keep the search winner. The extra 1,024 controls cover 1,000 distinct first-turn boards and 24 second turns. Seventeen second turns would change if sampled again.

[ReleaseReplay](../../Profiling/ReleaseReplay.swift) uses the public thinking sequence. It checks progress, legality, the final action and the turn seed derived by the app. The offline flag rejects a timed-out search or unavailable model. The CPU-only panel overlaps the main draw study and contributes no additional games.

## Complete records

```sh
swiftc -swift-version 6 -parse-as-library -O -j 1 -I .build/release .build/release/KadoRules.o \
  -target arm64-apple-macosx27.0 Training/Profiling/RecordedTables.swift -o "$D/RecordedTables"
python3 Training/Profiling/recorded_tables.py "$D/inputs" "$D/RecordedTables"
python3 Training/Profiling/continuation_replay.py "$D/ReleaseReplay" "$D/inputs" "$D/later"
```

[The rules check](../../Profiling/RecordedTables.swift) replays both study arms and both three-computer arms. It checks each score and identifies the actual mover after passes. The continuation check visits each recorded level 30 position after that seat's opening, using the board before that move. Progress is checkpointed in groups of 240. To resume the same run, use the same binary, input files, output directory and batch size.

The continuation check writes `summary.json` and exits with a failure on any disagreement with the CUDA game records. Preserve those counts. Investigate each difference with the unmodified H30 Swift reference and the app engine on the same board and seed.

```sh
python3 Training/Profiling/continuation_reference.py "$D/ReleaseReplay" "$D/inputs/30-games.jsonl" \
  "$D/later/summary.json" "$D/routes"
```

[The comparison](../../Profiling/continuation_reference.py) reconstructs the original search from the revision, patch list and SHA-256 values in H30. It runs both the reference and the release with the default CPU split and with CPU-only models. The comparison requires each pair of implementations to agree independently on each route. It checks that the release repeats its first answer on the default route. Read `routes.json` alongside the original differences. The CPU-only route is a diagnostic control. The shipped level continues to use the specified split.

To expand this check to all level 30 turns from both affected games, read `plies` for games 1006 and 2245 in `turns.jsonl`. Use each recorded prefix and `seed_at(gameSeed, ply)` in ascending game and placement order. Feed the same 38 inputs to the generated H30 binary and to `ReleaseReplay`. Hash the matching rows as compact JSON arrays of `[game, ply, seed, action]` without a trailing newline. The [paired result](affected-games.json) keeps each route separate.

## Independent tables

```sh
python3 Training/Profiling/table_trials.py "$D/tables" check --workers 2
python3 Training/Profiling/table_scores.py "$D/tables" "$D/report" --selection Training/Results/F1/screen.csv
```

The selection file fixes the previously chosen lineups. The checks run fresh games at all 30 ratings, including all games in which 30 can be the rival. The level 30 anchor uses the rounded sum of 2,564 and the primary paired estimate 59.97844509617936. New probes must use a new directory. To split the workload by proxy level, pass `--through-level 29` and `--from-level 30` to two separate trial commands.

## Simulator trace

Use the [leased simulator workflow](../../../README.md#build-and-test). Run the tests with parallel clones disabled. The full-game test uses the first three-computer H30 seed, 4256496035105980893, and the ordinary turn driver. It plays as green through the precise input path. Save the corresponding motion trace and the completed game before resetting progress or returning the lease. Use the [game verifier](../../Profiling/verify_level_game.py) to match reported seeds to the saved moves, verify the lifetime of each decision's tree and produce the game-specific Core AI inputs.

```sh
python3 Training/Profiling/verify_level_game.py "$D/motion.jsonl" "$D/session.json" "$D/game.json" --probes "$D/turns.jsonl"
"$D/ReleaseReplay" 30 "$D/turns.jsonl" > "$D/answers.jsonl"
```

## Additional normal-table check at the ceiling

The first 416 games at the ceiling had 146 first places and 235 top-two finishes. Before seeing the rest, we fixed a second set of 512 games, with no change to the deployed table. Each block of 32 games covers all four colours equally. Block seeds run from 22069000 through 22069015. The [replication](../../Profiling/ceiling_replication.py) verifies that every new game seed is distinct from the tuning and primary check seeds. It records both runs and their pooled result. Keep the 30-level aggregate based on the original 512 games per level so the ceiling has the same weight as the other anchors.

```sh
python3 Training/Profiling/ceiling_replication.py "$D/tables" "$D/report/ceiling.json" --workers 2
```
