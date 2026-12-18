# Kado long-think experiments

The [thinking interface](../../THINKING.md) was released independently at `cc84c90070341f01367360d831bd27b04cb243dd` on `renewal/v2-thinking`. The app forwards one `Opponent(level:).thinking(in:seed:)` sequence from its computer-turn driver. It consumes ranked legal placements and work progress from each snapshot, then applies the single decision. Launch-time model registration stays in the existing cancellable session.

## Evaluation protocol

A four-seat rotation uses four different game seeds. Ties count as half a point against each opponent. The challenger plays equally often from every seat. The standard error treats the entire game as a cluster, since finishing first against three rivals does not give three independent observations. The 95% interval uses the estimate plus or minus 1.96 game standard errors. A separate Python implementation resamples complete four-seat groups 5,000 times.

Exploration games choose which settings earn a separate test. Each adoption test uses a fresh seed and holds every rating through the previous champion fixed. Half the games put the challenger against three copies of the champion. One quarter use two champions and the preceding level. The other quarter use one of each of the three strongest existing levels. Rival positions are shuffled before rotation. The direct estimate pools only comparisons with the previous champion. The Bradley–Terry estimate uses all three opponents at their fixed ratings. Both estimates must reach +50 Elo with a 95% lower limit of at least +25.

Elapsed time includes generating legal moves, encoding, inference, tree search and playouts. The model is warm. The phone estimate multiplies the slowest measured Mac decision by four, including CPU fallback. This retains the previous allowance for an older A14-class CPU and unavailable accelerators. The estimate is not a device measurement. A Mac maximum over 2,500 ms fails the 10-second condition.

## Search experiments

These are development sets with fresh seeds for each run. **The early parallel results are exploratory only.** An overlapping-call regression on the development Mac could change a default Core AI function's output. The revised runtime uses one warmed function pair per simultaneous game, held through the output copy. It includes the app team's isolation and simulator fixes from `77c95d1`. Numeric comparisons from the earlier shared-function runtime do not qualify a level. The performance column uses direct comparisons with level 26. Several experiments shared a table with another challenger, so their opponent mixes differ.

| Variant | Games | Elo gap vs 26 | 95% interval |
| --- | ---: | ---: | ---: |
| 32 proposals, wider terminal race | 192 | +0.9 | −41.2 to +43.0 |
| More endgame playouts | 192 | +15.4 | −24.7 to +55.5 |
| One value-guided rival cycle | 160 | +42.6 | −1.3 to +86.4 |
| Three response samples with a choice of follow-ups | 160 | +64.8 | +20.1 to +109.5 |
| Same follow-ups, separate three-champion check | 768 | +24.9 | +6.9 to +43.0 |
| Single max-n line after initial screening | 160 | +28.3 | −16.9 to +73.5 |
| Branch to a second future mover turn | 160 | +31.6 | −13.4 to +76.6 |
| Two cycles of policy-guided play | 192 | +37.5 | −0.4 to +75.4 |
| Policy tree, 16 roots | 256 | +80.1 | +48.4 to +111.8 |

The first 1,024-game evaluation of the 401-position policy tree used the CPU backend before isolation. It gained +77.6 Elo directly (+60.1 to +95.0) and +71.8 in the mixed fit (+55.6 to +88.0). One decision under concurrent load took 2,792.5 ms, which projects to 11.17 seconds. This build failed the latency requirement. We reran the same schedule with isolated functions and also tested a smaller search.

A two-line max-n prototype exceeded the timing limit in a loaded 64-position run. Its slowest Mac decision took 2,706.2 ms, including 2,502.2 ms waiting on inference, for a 10.82-second phone estimate. It was excluded before playing the single-line version.

## Reproduction

Run the Release executable from the package root. Each self-play process uses up to four game workers. Fixed-work matches remove the short live deadline from the anchors. The long search retains a safety deadline. The archived experiment revisions can be read from the repository history.

| Revision | Arguments after `KadoCalibration neural` |
| --- | --- |
| `b1eb3fa` | `compare 48 271102 breadth finish 26 26` |
| `2e2f8f8` | `compare 40 271103 anticipate followup 26 26` |
| `2e2f8f8` | `compare 192 271104 followup 26 26 26` |
| `38533b9` | `benchmark 1 271106 maxN horizon` |
| `37b17ca` | `compare 40 271107 principal horizon 26 26` |
| `275155b` | `compare 64 271109 tree 26 26 26` |
| `16187d0` | `--cpu compare 48 271113 trajectory 26 26 26` |
| `a0458a3` | `--cpu compare 128 271116 opening 26 26 26` |
| `712f53b` | `--cpu gate 256 271114 tree 26` |

## New teachers and training

The original checkpoint has a 48-channel tower, four residual blocks and 238,545 parameters. It emits spatial policy features, piece logits, relative seat margins and ownership probabilities. We also fitted a candidate with the same architecture on 4,096 new games and 301,747 decisions. CPU-only specialization and four game workers produced 171,882 level-26 decisions, 66,405 from level 25 and 63,460 from levels 22–24. All replays, legal targets, inventories and final cell labels passed the consistency checks.

The split used 3,584 training games, 256 validation games and 256 test games. The candidate starts from the first checkpoint and learns from the two strongest teachers. Training transforms legal-move indices, ownership labels and board planes together. The priors use phase scales estimated on the first 1,024 training games. On the validation split, top-choice agreement with level 26 increased from 50.00% to 56.61%. Epoch 12 was selected. The test split gave 56.35% agreement, 88.23% top-four recall and a margin MAE of 3.649. See [metrics and checksums](refinement.json).

The converted research asset occupies 976,065 bytes. The maximum absolute errors relative to PyTorch were 7.93e−6 over 32 individual positions and 6.02e−6 over 512 batched positions. The experiments load a separate model only for named challengers, leaving the numeric anchors on the shipped checkpoint.

A second experiment ranked frequent opening continuations by seat from the same training split. It required 128 observed games per line and shrank the empirical point rate towards the seat average. The opening book on its own gained +8.4 Elo in 512 independent games with a 95% interval of −13.5 to +30.3. That improvement is inconclusive.

The following commands use a fresh output directory and the [original training checkpoint](../README.md). Run from the repository root with the training tools at revision `a0458a3`.

```sh
swift build -c release -j 4
mkdir -p Training/runs/deep
.build/release/KadoTraining neural 4096 271111 Training/runs/deep/teachers.jsonl
.build/release/KadoTraining encode Training/runs/deep/teachers.jsonl Training/runs/deep/positions.bin
.build/release/KadoTraining ownership Training/runs/deep/teachers.jsonl Training/runs/deep/owners.bin
cd Training
export OMP_NUM_THREADS=2 VECLIB_MAXIMUM_THREADS=2
uv run --frozen python check.py runs/deep/positions.bin runs/deep/owners.bin
uv run --frozen python openings.py runs/deep/teachers.jsonl
uv run --frozen python -u refine.py runs/verified/kado.pt runs/deep/positions.bin runs/deep/owners.bin runs/deep/kado.pt
uv run --frozen python convert.py runs/deep/kado.pt runs/deep/positions.bin runs/deep/teachers.jsonl runs/deep/Refined.aimodel runs/deep/Reference.json
uv run --frozen python verify.py runs/deep/kado.pt runs/deep/positions.bin runs/deep/Refined.aimodel
cd ..
.build/release/KadoCalibration neural --model Training/runs/deep/Refined.aimodel compare 56 271117 tree 26 26 26
```

The previous pipeline's checkpoint can be placed at `Training/runs/verified/kado.pt` or passed by its actual path. The logged hashes identify this run. Retraining on MPS can introduce floating-point differences.
