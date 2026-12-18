# Kado long-think experiments

**Ship levels 27 and 28. Stop at 28.** All 26 earlier ratings and their Release search budgets stay fixed. Comparisons against the immediate predecessor and the full fits are separate checks. The confidence limits are for the increase over the previous published rating.

| Step | Fitted Elo | Fixed-anchor gap and 95% CI | Direct gap and 95% CI | Decision |
| --- | ---: | --- | --- | --- |
| 26 to 27 | 2,421 | +63.58 [+47.67, +79.48] | +68.27 [+51.21, +85.33] | Adopt |
| 27 to 28 | 2,508 | +86.60 [+70.45, +102.75] | +85.85 [+68.34, +103.36] | Adopt |
| Twice the visits above 28 | 2,531.51 experimental | +23.51 [+1.51, +45.51] | +17.20 [−6.62, +41.03] | Reject |

The [thinking interface](../../THINKING.md) was released independently at `cc84c90070341f01367360d831bd27b04cb243dd` on `renewal/v2-thinking`. Have `ComputerEngine` forward one `ThinkingSequence` from `Opponent(level:).thinking(in:seed:)`. Each `ThinkingEvent.snapshot(ThinkingSnapshot)` supplies progress and up to three `ThinkingCandidate` values with a move and relative strength. Consume the single `.decision(Move?)` to apply the move. The sequence starts lazily and coalesces at 100 ms intervals. A quick move still gives a replayable snapshot. The direct `chooseMove` path allocates no reporting stream. Launch-time model registration stays in the existing cancellable session.

## Final Release timing and energy

The [published profiles](LongThink/public-timing.txt) were timed one decision at a time on the same 411 positions after all self-play had stopped. The table reports median / p95 / maximum in milliseconds. The phone column multiplies the slower specialization at each percentile by four. The acceptance column also includes the slowest measured Release decision from all concurrent trials of the corresponding policy.

| Level | Mac default | Mac CPU only | Phone estimate on corpus | Slowest Mac under load | Phone bound including load |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 27 | 77 / 123 / 137 | 91 / 125 / 178 | 366 / 501 / 710 | 2,129 | 8.52 s |
| 28 | 154 / 227 / 266 | 165 / 221 / 261 | 659 / 907 / 1,066 | 1,377 | 5.51 s |

Default mean times were 62 ms and 116 ms. Level 27 consumed 56 / 91 / 109 ms of process CPU time by default and 92 / 126 / 173 ms on CPU-only specialization. For level 28 the corresponding numbers were 126 / 172 / 208 and 167 / 220 / 256 ms. Median network inputs rose from 265 to 497. All 1,644 Mac thermal-state readings were nominal. The much larger concurrent maxima are sensitive to machine load. They do not mean a typical level-27 move is slower than a level-28 move.

Two five-second Core AI traces showed MPSGraph execution and no ANE hardware intervals. The trace of level 28 recorded 2,478 batch and 29 single calls to KadoTree, in addition to the original graph's warm-up calls. No physical iPhone, per-move ANE energy reading or device heat measurement was available. The earlier timing samples below document the individual gates and are separate from this final back-to-back measurement.

## Level 28

**Adopt at 2,508 Elo.** The tree-trained checkpoint passed the same test that the preceding network failed. Its [1,024 games](LongThink/28.txt) gave 466 first-place finishes, including ties. The challenger won 1,348 comparisons against level 27, drew 166 and lost 790 for 62.11% of the points and +85.85 Elo (95% CI +68.34 to +103.36). In the 512 games with three copies of level 27 the gap was +84.89 (CI +62.30 to +107.48). Holding all 27 ratings fixed gave [2,507.60 Elo](LongThink/28.json), a gap of +86.60 (CI +70.45 to +102.75). The whole-rotation bootstrap gives +70.73 to +102.80.

The original 976,070-byte graph serves 25–27. Level 28 uses the 976,072-byte `KadoTree.aimodel`. The combined assets total 1,952,142 bytes. The [arm64 iOS Release link](LongThink/ios-size.txt) measured 818,376 bytes of code plus a 1,952,793-byte resource bundle versus 345,968 bytes in the baseline search client. The increase was **2,425,201 bytes**, within 15 MB. The intermediate network trained on 25–26 remains outside the app. SwiftPM copies both published assets into the existing resource bundle. The public launch task still calls `KadoNetwork.prewarm()` once and awaits `serveUntilCancelled()`. Both networks share the session's request limit and cancellation behavior. Each specialization has its own function pairs. The simulator reads the two parameter tables at identical byte offsets after checking the file digests.

[Matched level-28 measurements](LongThink/tree-teacher-timing.txt) in milliseconds are shown below. The timing screen used the exact candidate weights before activation. The maximum over 19,442 turns at three simultaneous tables was 1,376.62 ms, implying **5.51 seconds** with the fourfold allowance. No search reached its safety timer.

| Level 28 | Median | p95 | Max |
| --- | ---: | ---: | ---: |
| Default, wall | 142.55 | 203.28 | 259.05 |
| Default, process CPU | 110.56 | 150.31 | 192.02 |
| Default, inference wall | 106.13 | 159.40 | 193.25 |
| CPU only, wall | 141.06 | 196.36 | 229.09 |
| CPU only, process CPU | 143.04 | 199.04 | 223.13 |
| Three simultaneous games, wall | 145.42 | 219.11 | 1,376.62 |
| Phone estimate, slower serial path at each percentile | 570.18 | 813.13 | 1,036.22 |
| Phone estimate including concurrent game load | 581.67 | 876.42 | 5,506.49 |

## Level 27

**Adopt at 2,421 Elo.** The published policy uses the original checkpoint. The first two turns take a legal policy ranking. With 9–19 pieces left, the search estimates up to 16 root children and performs 6, 10 and 18 additional visits per surviving root in successive groups of up to 16, 8 and 4. The maximum is 264 tree positions plus the root. At each interior node, the mover selects the edge maximizing its own backed-up margin plus a policy-weighted exploration term. Each evaluation backs up a four-seat vector. Terminal leaves use the actual scores with the completion bonus capped for search utility. Seeded playouts resolve the short list in the middle game. Late turns use a broader terminal tournament and the existing solo solver.

The [1,024 scorecards](LongThink/27.txt) contain 256 games per seat and 19,322 challenger decisions. Level 27 finished first 418 times including ties. Against level 26 its record was 1,293 wins, 165 ties and 846 losses. The 59.70% point rate yields +68.27 Elo (95% CI +51.21 to +85.33). The subset with three level-26 opponents gave +67.57 (CI +45.86 to +89.27) over 512 games. With levels 1–26 fixed the [independent fit](LongThink/27.json) gives +63.58 (CI +47.67 to +79.48), or 2,420.58 before rounding. The rotation bootstrap gives +49.00 to +78.63.

[Release timings](LongThink/27-timing.txt) use 411 positions from six games. Times in milliseconds exclude launch specialization. CPU time measures all threads of the isolated benchmark process using the process CPU clock. Inference time is elapsed time inside the evaluator and can overlap CPU activity. The same 67 calls or fewer are made with either specialization.

| Level 27 | Median | p95 | Max |
| --- | ---: | ---: | ---: |
| Default, wall | 109.73 | 171.61 | 270.64 |
| Default, process CPU | 82.85 | 115.25 | 137.41 |
| Default, inference wall | 77.53 | 129.52 | 217.70 |
| CPU only, wall | 144.69 | 211.96 | 269.10 |
| CPU only, process CPU | 140.67 | 199.71 | 229.81 |
| Four simultaneous games, wall | 138.92 | 253.91 | 843.81 |
| Phone estimate, slower single-player path at each percentile | 578.76 | 847.83 | 1,082.57 |
| Phone estimate including concurrent game load | 555.67 | 1,015.63 | 3,375.25 |

The four-worker run completed without a safety cutoff. The longest observed move across those tests gives a 3.38-second phone estimate. A later three-worker comparison against the refined tree profiles recorded a slower level-27 decision at 1,630.23 ms (6.52 seconds projected). The deterministic budget controls the work on every device. In live play the wall timer leaves a small reserve for returning a result. The last fully ranked root is available when a batch expires. Cancelling the caller stops its search and abandons any in-flight inference.

The [numeric level 27 benchmark](LongThink/27-public.txt) repeated the corpus through `Opponent` after activation. With default specialization it took 99.74 / 150.79 / 181.02 ms (median / p95 / maximum), using 79.14 / 111.95 / 127.73 ms of process CPU. With CPU-only specialization the elapsed times were 152.66 / 214.76 / 249.15 ms, using 150.32 / 214.84 / 247.36 ms of process CPU. All 822 post-decision thermal-state samples were nominal. This repeat does not replace the higher concurrent maximum.

A release stress position with over 800 legal moves took 181 ms directly and 178 ms with the preview sequence. Both paths chose the same legal move. In an arm64 iOS 27 client that consumes snapshots, the binary plus bundle grew by 1,428,977 bytes compared with `02dd243` at level 27. The unchanged model is 976,070 bytes. Run `cd Training && uv run --frozen python size.py --baseline 02dd243` for the current comparison. This is a linked client measurement and excludes store packaging.

A separate five-second Instruments Core AI trace of the numeric level 27 benchmark recorded 2,166 four-input and 141 single-input MPSGraph executions, including warm-up probes. The ANE hardware interval table was empty. No per-move ANE duration, wattage, heat or battery life is inferred from that absence. The CPU clock is process CPU time, not joules. These measurements do not identify the backend a phone will select.

### Determinism and interruption

On a 51-ply unoptimized replay, the pre-existing 185 ms guard sometimes interrupted successive **unobserved** level-24 fallback searches in different rounds. Finishing a complete search took 285–421 ms in that diagnostic. The Debug build now uses the long safety guard, including on the fallback path. The original Release limits, seeded ordering, number of simulations and ratings of levels 1–26 are unchanged. On the same board, 12 direct, 12 observed and four complete-budget controls agreed after the change. The regression checks the full-work move as well as agreement between the public APIs. Comparing different interruptions or changing which model is available between calls is not a fixed-work comparison.

## Evaluation protocol

Measurements use an optimized Swift 6 build on an 18-core M5 Max, macOS 27.0.1 and Xcode 27.3 RC. Each self-play process uses at most four game workers. The overlapping training and calibration runs used at most 12 game workers combined. An earlier eight-game test could schedule an additional eight tasks over seven background workers. We reduced it to four tasks and capped each of two simultaneous reply searches at six tasks. Native framework thread counts were not measured.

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

The first 1,024-game evaluation of the 401-position policy tree used the CPU backend before isolation. It gained +77.6 Elo directly (+60.1 to +95.0) and +71.8 in the mixed fit (+55.6 to +88.0). One decision under concurrent load took 2,792.5 ms, which projects to 11.17 seconds. This build failed the latency requirement. A repeat with independent CPU function pairs at revision `ff2766f` reproduced every game seed, lineup and score. Both 1,024-line score streams gave SHA-256 `5b18d23f6025f9e27c7a91fa8e28135e2edef17642c4cf89942d0949c504f086`. The repeat took 253.46 / 529.81 / 2,375.73 ms for the median / p95 / maximum. We retained the smaller 265-position search because the estimated rating difference was only eight Elo and it left more timing margin. The repeat is not an additional 1,024 independent games.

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
| `912877b` | `gate 256 271121 compactTree 26` |
| `80af7f9` | `benchmark 6 260403 compactTree` |

Run `cd Training && uv run --frozen python gate.py Results/LongThink/27.txt` to recompute both estimates and intervals without running the engine.

## New teachers and training

The original checkpoint has a 48-channel tower, four residual blocks and 238,545 parameters. It emits spatial policy features, piece logits, relative seat margins and ownership probabilities. We also fitted a candidate with the same architecture on 4,096 new games and 301,747 decisions. CPU-only specialization and four game workers produced 171,882 level-26 decisions, 66,405 from level 25 and 63,460 from levels 22–24. All replays, legal targets, inventories and final cell labels passed the consistency checks. After introducing exclusive function pairs, we regenerated the complete teacher file and compared all 4,096 records byte for byte. They matched exactly.

The split used 3,584 training games, 256 validation games and 256 test games. The candidate starts from the first checkpoint and learns from the two strongest teachers. Training transforms legal-move indices, ownership labels and board planes together. The priors use phase scales estimated on the first 1,024 training games. On the validation split, top-choice agreement with level 26 increased from 50.00% to 56.61%. Epoch 12 was selected. The test split gave 56.35% agreement, 88.23% top-four recall and a margin MAE of 3.649. See [metrics and checksums](refinement.json).

In a 224-game comparison with isolated default function pairs, the refined 401-position tree beat level 27 by +77.25 Elo (CI +32.29 to +122.21). With 793 evaluations it scored +49.98 (CI +5.50 to +94.46) and took up to 2,758.58 ms on the Mac. The smaller search won 112 comparisons, tied 19 and lost 93 against the larger one. Only the 401-position candidate advanced to a separate adoption match.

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
uv run --frozen python verify.py runs/deep/kado.pt runs/deep/positions.bin runs/deep/Refined.aimodel --expert 26
cd ..
.build/release/KadoCalibration neural --model Training/runs/deep/Refined.aimodel compare 56 271117 tree 26 26 26
```

The previous pipeline's checkpoint can be placed at `Training/runs/verified/kado.pt` or passed by its actual path. The logged hashes identify this run. Retraining on MPS can introduce floating-point differences.

## First challenger against level 27

**Do not adopt the model trained on levels 25 and 26.** The favorable 224-game screening result did not carry over to the [independent 1,024 games](LongThink/refined-gate.txt). With all ratings through 2,421 fixed, it measured 2,458.12, a gap of +37.12 (95% CI +21.41 to +52.83). Against 27 it recorded 1,187 wins, 176 draws and 941 losses, or 55.34% and +37.24 (CI +20.10 to +54.37). The [separate calculation](LongThink/refined-gate.json) agrees. Against three copies of 27 alone it scored +31.30 over 512 games.

The [411-position timing check](LongThink/refined-timing.txt) measured median / p95 / max of 142.93 / 231.10 / 315.05 ms by default and 198.38 / 289.71 / 379.82 ms on CPU. The slowest of 19,204 decisions in the validation games was 1,811.49 ms. The earlier screening run reached 1,987.01 ms, or 7.95 seconds at 4×. The decision failed on strength. The Mac thermal state was nominal on all 822 benchmark reads. A temporary arm64 client containing both models added 2,424,492 bytes over the pre-neural baseline.

At revision `aaa4301`, use `KADO_SKILL_WORKERS=3 .build/release/KadoCalibration neural --model Training/runs/deep/Refined.aimodel gate 256 271125 tree 27`. The screen at `81da978` used the same arguments through the model path followed by `compare 56 271122 deepTree tree 27 26`. The timing command at `95343cd` used `benchmark 6 260403 tree`.

## Simulator check

The [probe](../Simulator/prepare.py) exports the committed package and the app snapshot at `74ab3a0` to a temporary project. The source worktree's app remains unchanged. The debug-only `-long-think-table` option in that copy resumes a recorded game at ply 33 with all three computers at the current strongest level. A small HUD reads the actual sequence on the main actor. It records progress, candidate legality, network work, display-link callbacks and the menu event. The app session still owns the visual treatment of the candidates.

On the iPhone 17 Pro Max simulator running iOS 27.2, the level-27 Debug turns took 2.10, 1.92 and 1.75 seconds, including the trip through the app's computer driver. The three searches each evaluated 265 positions with no fallback. The 17, 15 and 14 snapshots were at least 100 ms apart. The live menu test opened the game menu at 58% work, cancelled the active turn and returned Home without committing that move. Both UI tests passed.

The [recordings](LongThink/27-simulator.json) show an instrumentation effect. Repeated accessibility queries from the test runner coincided with 199–297 ms display-link gaps. In two runs without polling during play, all six turns had a p95 below 17 ms and a longest callback gap below 34 ms. The UI test observes the main run loop, not physical screen refresh or power. The first test deliberately keeps the **test runner** quiet while the app plays. A slow observer originally received queued snapshots together after a long frame. Delivery now coalesces on the consuming actor as well as at the producer. This follow-up is on the deep branch, leaving the handoff branch fixed.

We repeated both UI tests with level 28 and its own graph. The [three decisions](LongThink/28-simulator.json) took 3.03, 2.71 and 2.57 seconds on the simulator in Debug, each reaching 497 inputs. The HUD received 25, 23 and 21 snapshots with at least 100 ms between deliveries. Every turn had a display-link p95 under 17 ms and a longest interval under 31 ms. The [live capture](LongThink/28-live.png) shows the red turn with three candidates. The app recorded the menu opening at 34% work, then returned Home before applying a move. No physical phone was available.

To repeat the probe, run `python3 Training/Simulator/prepare.py` from the repository. In the printed temporary directory, use the `Client/Kado.xcodeproj` project and `Kado` scheme. Lease an iPhone 17 Pro Max through Simlock, follow its device-set instructions, and run these two Debug UI tests serially on the granted destination. Release the lease afterwards.

- `KadoUITests/PlayTests/testLongThinkReportsAndCommitsThreeMoves`
- `KadoUITests/PlayTests/testTheGameMenuRespondsDuringALiveSearch`

## Normal tables near the ceiling

The [shuffled-seat calibration](SEATING.md) supersedes these historical table targets. Blue always opens. These placement tests keep the human proxy in blue and count shared first or second places according to the game rules. They do not rotate the seats used for measuring the player's experience. The [input table, counts, timing and seeds](LongThink/tables.json) cover 4,880 games across screening and confirmation, including the earlier 27-level ceiling. The two `candidate` rows predate the accepted level 28 and never enter the final selection.

Red retains +135 Elo and is stronger than the player up to the final rating. Through level 24 all three original offsets apply. For each higher blue rating, we screened yellow/green pairs with the same normal-table objective as the table tuner. The loss is 1.5 times the squared first-place error from 0.30, plus the squared top-two error from 0.60, plus 0.75 times the squared red-comparison error from 0.40. We selected the lowest total loss among schedules where no seat gets weaker as the player improves. Between anchors, yellow and green interpolate in Elo. Each seat uses the original nearest-level rule, including ties. The ceiling lineup holds above 2,508. Neither welcome nor relief changes.

| Blue | Elo | Yellow / red / green | Fresh games | First | Top two | Points vs red |
| ---: | ---: | --- | ---: | ---: | ---: | ---: |
| 25 | 2,307 | 26 / 27 / 25 | 256 | 28.52% | 63.28% | 49.61% |
| 26 | 2,357 | 26 / 28 / 26 | 192 | 29.17% | 50.52% | 42.19% |
| 27 | 2,421 | 27 / 28 / 28 | 160 | 28.75% | 61.88% | 51.25% |
| 28 | 2,508 | 27 / 28 / 28 | 192 | 41.67% | 68.23% | 62.24% |

Across the 608 fresh games below the ceiling, the blue proxy reached **28.78% first and 58.88% top two**. At 26, top two remains low. The 26 / 27 / 28 / 25 alternative hit 33.33% and 64.06% in screening, but blue scored 53.91% against the rival. Its total loss was higher.

At the top, there is no stronger rival. An all-28 table gave blue 62.50% first and 83.85% top two over 192 games. Lowering green alone left the first rate above 58%. Changing only yellow to 27 gave 40.62% first and 69.79% top two in 96 screening games. The independent result above confirms the improvement, with both targets still exceeded. These are computer proxies, not human win probabilities.

Recompute the selected targets with `python3 Training/upper_tables.py Training/Results/LongThink/tables.json`. For any published lineup use `KADO_SKILL_WORKERS=<workers> .build/release/KadoCalibration neural --cpu seats <games> <seed> <blue> <yellow> <red> <green>`. Selection excludes all validation rows. The current validation seeds, in ascending level order, are 271132, 91852115, 91852116 and 91852111.

The earlier 26 / 27 / 27 / 26 run recorded a level-27 maximum of 2,129.40 ms. Including that comparison increases the conservative phone bound to **8.52 seconds**. The largest level-28 observation remained the 1,376.62 ms in its adoption match.

## Tree-teacher protocol

The last experiment for the step above level 27 uses a different training population. It learns from the tree policies themselves. Teacher ID 101 is the 401-input policy tree with the original checkpoint. ID 102 is the same tree with the checkpoint trained on levels 25–26. These identifiers occur only in the dataset. Regular opponents at levels 24–26 provide additional outcomes.

All 150,667 decisions in the [2,048-game dataset](tree-teachers.json) had valid targets. No full game duplicated the previous teacher file. The games are split by game into 1,792 for optimization, 128 for validation and 128 for testing. The first 512 training games set the prior scale in each phase by minimizing the negative log likelihood of ID 102's move under a softmax over territory scores. The candidate applies the learned policy residual at full strength and uses successive visit counts of 10, 20 and 40 on up to 16, 8 and 4 roots. That is at most 497 network inputs including the root. Model selection minimizes squared normalized validation RMSE plus 0.2 times validation policy loss. Training selected epoch 12. The 9,410 test positions gave a margin MAE of 3.95 points. Among 3,566 non-forced ID 102 decisions, the top move agreed 56.76% of the time and the top four contained the label in 89.57%. Maximum absolute conversion errors were 6.09e−6 for single inputs and 8.11e−6 for batches. The converted asset occupies 976,072 bytes. The [411-position screen](LongThink/tree-teacher-timing.txt) took 142.55 / 203.28 / 259.05 ms on the default backend and 141.06 / 196.36 / 229.09 ms on CPU for median / p95 / maximum. All post-decision thermal readings were nominal. The independent strength test uses a fresh schedule against the same level-27 anchor. No games from the preceding failed checkpoint enter this estimate.

```sh
mkdir -p Training/runs/trees
.build/release/KadoTraining trees 2048 271123 Training/runs/trees/teachers.jsonl Training/runs/deep/Refined.aimodel
.build/release/KadoTraining encode Training/runs/trees/teachers.jsonl Training/runs/trees/positions.bin
.build/release/KadoTraining ownership Training/runs/trees/teachers.jsonl Training/runs/trees/owners.bin
cd Training
export OMP_NUM_THREADS=2 VECLIB_MAXIMUM_THREADS=2
uv run --frozen python check.py runs/trees/positions.bin runs/trees/owners.bin
uv run --frozen python scales.py runs/trees/positions.bin
uv run --frozen python -u refine.py runs/deep/kado.pt runs/trees/positions.bin runs/trees/owners.bin runs/trees/kado.pt --lr 0.0006 --seed 271137 --expert 102
uv run --frozen python convert.py runs/trees/kado.pt runs/trees/positions.bin runs/trees/teachers.jsonl runs/trees/KadoTree.aimodel runs/trees/Reference.json
uv run --frozen python verify.py runs/trees/kado.pt runs/trees/positions.bin runs/trees/KadoTree.aimodel --expert 102
cd ..
.build/release/KadoCalibration neural --model Training/runs/trees/KadoTree.aimodel benchmark 6 260403 guidedTree
KADO_SKILL_WORKERS=3 .build/release/KadoCalibration neural --model Training/runs/trees/KadoTree.aimodel gate 256 91852027 guidedTree 27
```

## Test above 28

The next experiment keeps the published level-28 weights, priors and 16 roots. It doubles visits per surviving root to 20, 40 and 80, and doubles terminal trials. It can use up to 977 neural inputs per decision. The [timing screen](LongThink/doubled-timing.txt) recorded 307.22 / 420.88 / 511.84 ms at the median / p95 / maximum with default specialization and 288.03 / 379.23 / 493.94 ms on CPU. The [512 independent games](LongThink/doubled-gate.txt) kept all ratings through 28 fixed. The challenger won 558 comparisons with level 28, tied 93 and lost 501. Its 52.47% points imply +17.20 Elo (CI −6.62 to +41.03). The [fixed-anchor fit](LongThink/doubled-gate.json) adds +23.51 Elo (CI +1.51 to +45.51). Both upper limits fall short of a 50 Elo step. The longest of 9,590 moves took 1,367.98 ms under load. The experiment increased compute without enough strength to justify another level. The public range ends at 28.

```sh
.build/release/KadoCalibration neural --model Sources/KadoNeural/KadoTree.aimodel benchmark 6 260403 doubledTree
KADO_SKILL_WORKERS=3 .build/release/KadoCalibration neural --model Sources/KadoNeural/KadoTree.aimodel gate 128 91852029 doubledTree 28
```

## Verification

The final package was checked separately from self-play. `swift build -j 4` succeeded. `swift test -j 4 --no-parallel` passed 158 Swift Testing tests. `swift test -j 4 -c release --no-parallel` passed 165. The additional open-board check matched visible and direct moves on both active long levels. All changed Swift sources passed strict format lint. The two simulator UI tests passed at each new level.

From `Training/`, `uv run --frozen python -m unittest test_gate test_refine` passed three Python checks. The independent gate script reproduced all four checked-in rating summaries byte for byte across 3,584 distinct game seeds. The tree-trained checkpoint passed both the default and CPU-only Core AI paths and the simulator graph with a maximum absolute error below 0.00001 on the recorded Swift references.

## App handoff

Use the existing `KadoNeural` package product and preserve `Kado_KadoNeural.bundle`. Do not add another copy of either graph to the app target. The existing root task awaits `KadoNetwork.prewarm()` then `network.serveUntilCancelled()`. Forward one [thinking sequence](../../THINKING.md) per decision in `ComputerEngine`. Map the candidates to ghosts and the work fraction to progress. Keep the driver alive if the player accelerates the presentation. For Debug, route `-long-think-table` to `ComputerTable.longThinkTable` when creating a fresh match. The temporary simulator client adds only a diagnostic HUD and the launch hook. The app's actual presentation remains in the app workstream.

The early branch stays at `cc84c90070341f01367360d831bd27b04cb243dd`. The later consumer-side coalescing fix is in `aaa4301` on the deep branch. No changes to the app directory are part of these commits.

We rehearsed package merges against `893fb5f` and then `9b7f7e4` of the app branch in separate temporary directories. The overlapping edits in those snapshots were resolved as follows.

| File under the package root | Resolution |
| --- | --- |
| `Sources/KadoNeural/KadoNetwork.swift` | Keep the deep branch's two checkpoints and per-worker warm-up. |
| `Sources/KadoNeural/SimulatorGraph.swift` and `SimulatorInference.swift` | Keep the deep branch's weight selection and per-file digest check. |
| `Sources/KadoCalibration/Command.swift` | Keep the app branch's `validateLive` and `measureLive` cases and the deep branch's fixed-work rating call. |
| `Tests/KadoMatchmakingTests/ComputerTableTests.swift` | Keep separate assertions for 25–26 and the new levels. |
| `README.md` | Keep the app's latest launch and skill-estimation instructions together with the two-asset bundle, long levels and thinking API. |

One app-branch test still asserted an upper bound of 26 and 24 fixed ratings. The [three-line patch](LongThink/upper-tests.patch) updates only those assumptions. If they are still present after merging, run `git apply --check Training/Results/LongThink/upper-tests.patch` followed by `git apply Training/Results/LongThink/upper-tests.patch`. The search-only boundary remains 24. The calibration anchors extend through 26. The first rehearsal passed the 40 selected level, table, calibration and fitting checks. The later combined package passed all 183 Release tests with this change.
