# Reproducing the 2.2 checks

Run the host checks from a clean checkout on macOS 27. Use a fresh output directory. The Swift tools use the package's installed opponents. The independent Rust verifier runs only on the Mac.

## Existing decisions and move analysis

Generate the first 768 mixed games from seed 271225 with the [X1 procedure](../E1.md#decision-replay). If reusing a corpus, check SHA-256 `a1169f133049dbd9a75ca929c79c304519f9e3b29b291618fda76bb2f8c230d2`. The exporter hooks are added to temporary copies of the two commits.

```sh
set -eu
D="$(mktemp -d)"
export PYTHONDONTWRITEBYTECODE=1 RAYON_NUM_THREADS=2 VECLIB_MAXIMUM_THREADS=1
cargo build --manifest-path Training/Engine/Cargo.toml --bin kado-engine --locked --release -j 2 --target-dir "$D/rust"
"$D/rust/release/kado-engine" legacy 768 271225 "$D/corpus.jsonl" 2
PYTHONPATH=Training/Profiling python3 - "$D" <<'PY'
from pathlib import Path
import prepare, sys
root = Path(sys.argv[1])
prepare.build(root / "base", "46cb1fd", False)
prepare.build(root / "candidate", "HEAD", False)
PY
python3 Training/Profiling/replay.py "$D/base/.build/release/KadoTraining" "$D/corpus.jsonl" "$D/before"
python3 Training/Profiling/replay.py "$D/candidate/.build/release/KadoTraining" "$D/corpus.jsonl" "$D/after" --reference "$D/before"
```

## Spatial decisions

The [probe generator](../../Profiling/release_probes.py) checks out only the files it needs via `git archive`. It reproduces the 64 historical games by their original indices and verifies their digest. On the first 16 games it records the CPU-only level 29 decisions from `9ab422eb` while streaming predictions to the independent verifier. The original batch count, prediction count and pass coverage must all agree. The level 30 inputs come from `76027981` and use the non-forced move k14 selected from each game. Their seeds, wire actions and the installed graph and index are checked before search.

The [Swift runner](../../Profiling/ReleaseReplay.swift) reads one real sequence per probe and rejects illegal candidates, decreasing progress, multiple decisions, fallback, timeout or a different move. The installed 30 uses default Core AI for wide batches and CPU lanes for the rest.

```sh
python3 Training/Profiling/release_probes.py "$D/spatial" --prepare
swift build -c release --product KadoCalibration -j 4
swiftc -swift-version 6 -parse-as-library -O -j 1 \
  -package-name "$(basename "$PWD" | tr '-' '_')" -I .build/release \
  .build/release/KadoAI.o .build/release/KadoRules.o .build/release/KadoNeural.o \
  -target arm64-apple-macosx27.0 Training/Profiling/ReleaseReplay.swift -o "$D/ReleaseReplay"
cp -R .build/release/Kado_KadoNeural.bundle "$D/"
"$D/ReleaseReplay" 29 "$D/spatial/29.jsonl" > "$D/level29.jsonl"
"$D/ReleaseReplay" 30 "$D/spatial/30.jsonl" > "$D/level30.jsonl"
python3 Training/Profiling/release_summary.py HEAD "$D/corpus.jsonl" "$D/before" "$D/after" \
  "$D/spatial" "$D/level29.jsonl" "$D/level30.jsonl" "$D/replay.json"
```

The optional opening sampler is isolated to the final choice of level 30. Its runtime setting lives in `Sources/KadoAI/Level.swift`. The [separate check](openings.json) used the same games and move seeds as the two 96-position panels in `90c71517`. Only the temporary variant used `.extended(opening: .d2)`. The comparison covers one forced move per panel. Changing this setting requires a new decision check for the chosen opening policy.

## Tables

Run exploratory fits outside the checkout because they generate Swift source. The two exploratory commands run independently. The first chooses from a coarse grid and the second evaluates the normal table at exact and neighboring ratings. The upper screen compares proposals with matched seeds. For each of the last three levels, each mode’s two lowest-loss lineups receive another 96 games. The final screen scores those lineups over 128 games apiece. The check stage omits opponent overrides, so it always uses the compiled table. Its inputs must be collected again in a new directory if the deployed choices change.

```sh
P="$PWD/.build/release/KadoCalibration"
mkdir -p "$D/grid/Sources/KadoMatchmaking" "$D/refined/Sources/KadoMatchmaking"
(cd "$D/grid" && "$P" tune 8192 22040001 > tune.log)
(cd "$D/refined" && "$P" refine-normal 2048 22040002 > refine.log)
python3 Training/Profiling/table_trials.py "$D/tables" base
python3 Training/Profiling/table_trials.py "$D/tables" screen
python3 Training/Profiling/table_trials.py "$D/tables" refine
python3 Training/Profiling/table_trials.py "$D/tables" check
python3 Training/Profiling/table_scores.py "$D/tables" "$D/report"
```

## Simulator checks

Run the app tests through the leased simulator workflow in the [project instructions](../../../README.md#build-and-test). Disable parallel test clones. The Japanese full-game test uses normal presentation, a green human and three level 30 opponents. For timings keep Debug tracing enabled and build with `SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule`. Retrieve the matching motion JSONL in the simulator application's Caches directory and `Library/Application Support/Kado/session.json` before the next reset or lease release. Use [the verifier](../../Profiling/verify_level_game.py) to check the game and optionally replay every computer turn with default Core AI.

```sh
python3 Training/Profiling/verify_level_game.py "$D/motion.jsonl" "$D/session.json" "$D/game.json" --probes "$D/turns.jsonl"
"$D/ReleaseReplay" 30 "$D/turns.jsonl" > "$D/answers.jsonl"
```
