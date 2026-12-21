# Kado

Offline four-player corner placement on a 20×20 board. This Swift 6.2 package targets iOS 27 and macOS 27 and has no external dependencies. Open `App/Kado.xcodeproj` and use the shared `Kado` scheme for the iPhone app.

- **KadoRules** owns piece geometry, legal moves, forced passes, scoring and replay. Rows run down from zero. Blue opens at (19, 0), followed by yellow, red and green.
- **KadoAI** provides seeded opponents, [live thinking reports](THINKING.md) and move analysis. Levels 1–24 use search alone. Levels 25 and above use the prewarmed network when available. `try await Opponent(level: level).chooseMove(in: position, seed: seed)` runs off the main actor, throws on cancellation and returns `nil` at game end.
- **KadoMatchmaking** supplies `PlayerProfile`, its `nextTable`, calibrated Elo values and `GamePerformance`. The dealt `Seating` assigns the human, the rival and the two other opponents. The first five eligible games measure skill.
- **KadoCalibration** fits the upper levels and move-quality mapping by four-player self-play on macOS. Tuning the three tables is a separate command.
- **KadoNeural** bundles three local Core AI models and runs their predictions off the main actor. The search only depends on a Swift evaluator protocol in **KadoAI**.
- **KadoTraining** exports seeded teacher games, validates replays and generates board features and ownership labels. See the [training and conversion instructions](Training/README.md).
- The [offline Rust engine](Training/Engine/README.md) batches many games for PyTorch training. The [engine measurements](Training/Results/ENGINE.md) include the differential checks and the Swift decision replay. The app has no Rust or Python dependency.

## Game lifecycle

1. Keep a `SeatCycle` alongside the profile. The welcome game is blue. Each subsequent group of four deals contains every human colour once. The next cycle starts with a different colour than the previous one ended with. The rival can take any of the three computer seats from the first game.
2. Preview `profile.nextTable.assigning(cycle.next)`. Deal once when creating a match with `cycle.deal(using: &random)`. Keep that table for the whole game. `table.human`, `table.rivalSeat`, `table.computers` and `table[player]` describe the actual seats.
3. Start `Game(human: table.human)`. The official board and turn order never rotate. A move’s origin is the top left of the oriented bounding box. Passes happen automatically.
4. Project the position with `let view = BoardPerspective(table.human)` and `game.position.viewed(from: view)`. Use the visible position for legal candidates, placement assistance, inspector cells and hints. `view.screen(_:)` maps either a move or a cell to the display. `view.canonical(_:)` maps it back. Apply a confirmed screen move with `try game.play(view.canonical(move))`.
5. Save the record, table, profile, remaining cycle and seed together. Restore with `try Game(record: record)`. Compute the turn seed with `level.decisionSeed(gameSeed:afterPlacements:)` using the saved game seed and the number of moves in the record. Levels 1–29 use the original sum. Level 30 advances the arena stream once per placement, including forced moves. The human seat in older records defaults to blue.
6. When `position.finalScores` is available, call `profile.finish(scores, against: table, analyses: completed)` once. A resignation uses `profile.resign(against: table, analyses: completed)`. The table determines whose decisions and results are counted. Both APIs record the human colour.

## iPhone integration

The main-actor `GameModel` owns navigation and settlement. The computer driver calls `ComputerEngine.choose(in:level:seed:observe:)` for each computer. It publishes projected candidates in `thinkingSnapshot` while the final decision stays in official coordinates. `Opponent` selects the policy from `Level`, keeping the app and calibration on the same ladder. The live opponent and the human move analyser have separate budgets.

In ranked games, `Match` stores each successful human decision with its pre-move position in memory. A separate utility task resolves that queue. The atomic save includes the verified record, analyser identifier, completed evaluations, failure reasons and recovered timeout indices. Replay reconstructs the original positions without serializing board caches. Home and backgrounding cancel the worker. An interrupted settlement resumes from the saved decisions, including a requested resignation that was waiting on a timeout. A settled receipt is never re-rated.

The save lives in `Application Support/Kado/session.json`. If decoding fails, the recovery screen keeps retry and repair available. Repair preserves the original under `Kado/DamagedSaves` before replacing only unreadable sections. The seat cycle has its own recovery item. Reset progress removes the cycle, recovery copies and learning history while preserving preferences.

Tap a seat to inspect counts, numbered moves or neighboring squares. While a piece is selected, tap to preview immediately and pinch to zoom. The locator cycles through legal moves in the current orientation first. The final board reopens for inspection without updating the result again.

### Practice in test environments

Debug enables Practice at compile time. Release starts with Practice hidden. The shared [launch check](App/Kado/Model/PracticeAccess.swift) requires a usable network path and a verified sandbox transaction from [StoreKit](https://developer.apple.com/documentation/storekit/apptransaction/shared). Production, Xcode, unverified or unknown results, offline launches and lookup errors leave it hidden. Normal play remains available offline. The decision lasts for this launch and is never written to disk.

Tap Practice on Home to set one level for all three opponents or select a colour and set its level independently. The first selection defaults to 30. A rematch preserves the levels clockwise relative to the player. Practice has its own shuffled colour cycle and resume action. Its [optional save slot](App/Kado/Model/PracticeProgress.swift) holds the selection, seats, game seed and move record. A damaged practice slot can be discarded independently. Reset progress clears both slots.

Only the ladder match kind can create a `LadderResult`. Practice shares the board, computer turns, move seeds, coaching, haptics and personal control preferences. It uses official board scores and skips rating analysis, profile updates and rating feedback. See the [internal test notes and review disclosure](Marketing/TestFlight/2.2.0/7).

### Thinking, planning and feedback

`GameModel.canPrepare` enables the tray, gestures and inspector while an opponent thinks. `PlacementModel` checks a plan in the displayed position with `canPlace(_:for:)` and `assistedMove(near:for:)` for the human seat. Recheck the exact cells after each reply. Only `GameModel.humanTurn` enables confirmation. A drop started during another turn always needs confirmation, even if control returns during the drag. Plans stay in memory and never enter the saved record until played.

`TurnPace` sets the presentation interval. `GameModel.hurry()` shortens the rest of this round while the current search keeps its seed and budget. The stored speed remains the base preference. Orientation, hand position and pace are independent of the rating model.

Use [the motion and haptic values](Training/Results/E1.md#motion-and-touch) when adding interactions. `Haptics` manages the engine and applies the Full, Subtle or Off setting from `Preferences`. The optional Debug trace records frame numbers and pattern decisions. See the [trace check](Training/Results/E1.md#core-haptics) for inspecting a finished capture.

### Learning on the device

`PlayerHabits` travels with the atomic save across games and changes of seat. The tray stays in catalogue order. A piece starts facing its most frequent on-screen direction after three uses with a clear leader. Five consistent touches can change the thumb side for the next selection. An active drag keeps its original clearance. Nearby corrections after rejected drops and adjusted plans influence the next lift only when the placement succeeds.

Normal and Fast remain the base speeds. Active human turns and hurry taps influence presentation. Pauses, long absences, opponent search time and ignored taps add no samples. Two consecutive attempts with the same rule error show a three-second reminder. Passing over cells during a drag does not count.

The archive stores bounded summaries. Touch positions and turn timestamps stay in memory. Each learner can be repaired separately. Reset progress clears all five along with recovery copies.

A confirmed tap starts the tray animation while its ghost stays visible. Only a successful placement updates the record, inventory and learned orientation. Each active-game save submits a complete snapshot to a serial writer for atomic replacement. Deactivation and reads wait for pending writes. Returning Home, settling a game, retrying and resetting save synchronously. If the latest write fails, play pauses with the current position available for retry.

See the [E2 verification results](Training/Results/E2.md) for the learning exercises, five-square placement timings, accessibility review and level-by-level decision replay.

## Measuring skill

Capture the position immediately before each human move. After the move succeeds, start a task alongside the computer turns. Keep the task handle with the active game.

```swift
let before = game.position
try game.play(move)
let task = Task(priority: .utility) {
  try await MoveAnalysis.analyze(move, in: before)
}
```

Create `DecisionHistory(human: table.human)` for the match. The app uses `DecisionHistory.remember(_:before:)` and `HumanDecision.evaluate(using:)` to associate each result with one human move. Analysis runs off the main actor with a 250 ms deadline. Cancel on leaving the game and ignore stale replies. `DecisionFailure` separates timeouts, analysis errors and mismatched results. Earlier saves with undifferentiated `expired` indices retain those as `legacyUnknown`.

During the final board pause, `settling(using:)` finishes any pending first attempts and retries only timeouts, once, with a shared deadline of 1.5 seconds. At most two retries run at once. Both use the remaining budget without the individual 250 ms limit. A resignation only retries known timeouts. Apply the verified decisions to the profile once. Each decision counts at most once, regardless of completion order.

Display `profile.measuringProgress` out of `PlayerProfile.measuringGames` while `profile.shownRating` is nil. Every completed game advances measurement. An early resignation with fewer than eight distinct, non-forced human analyses records fourth place without changing measurement, rating, uncertainty or table selection, apart from streak relief. After measurement all resignations use the normal fourth-place update. After the fifth eligible game, display `shownRating` and `profile.lastChange?.delta`. The first visible change, including the fifth qualifying game, and every subsequent change preserve the sign at tied or outright extremes. First place cannot lose rating, a lowest score cannot gain it, and a four-way tie leaves it unchanged. The returned `RatingChange` contains the human colour, placement, previous estimate and current estimate. Use `profile.nextTable.assigning(cycle.next)` to preview the next game. It uses `ratingEstimate` even while the number is hidden. Old JSON retains its rating, history and streak. Legacy profiles without a separate progress count retain their completed progress.

The default `MoveAnalyser.reference` scores every legal move with level 24's territory evaluation. It reports the fraction of alternatives no better than the choice, the gap to the best in population standard deviations, legal count and phase. It uses the strongest search plan's shortlist and prior weight. When the chosen move makes the shortlist, the analyser plays one deterministic principal line to the end for each contender and ranks the resulting utilities. Each continuation runs once, so it can skip the tournament's reply cache. An excluded move already has a forecast percentile of zero. The opening uses a single candidate. Decisions with at most three choices or a standard deviation below 0.1 are forced. `GamePerformance(analyses: analyses, for: table.human)` ignores them and decisions by other seats. It returns `nil` without usable evidence.

The development curve covers levels 1–20. Agreement with the reference's reply choices and the frequency of reaching its 16-candidate shortlist help distinguish the deeper searches at levels 17–20. A refinement fitted to that range requires at least four reply observations spanning the opening and middle game. A second general curve fits levels 21–24. A logistic model weights the territory curve using reference ranks, retained value, forecast ranks and the difference in normalized loss between evaluations.

The strongest policies often choose a different contender than the reference. Two classifiers fitted to levels 21–28 look for precise openings and for later alternatives within the policy's 32 candidates. The two signals must agree to move the upper estimate substantially. They use the rank, loss and forecast values already in each analysis. This adjustment needs at least two early forecasts and four later ones. There is no extra inference. Only the human’s decisions enter the model. The opponent levels and the table rating are unavailable to it.

The curves use nonnegative ridge coefficients and pool adjacent calibration points that would reverse their order. The two general curves meet halfway between levels 20 and 21. With enough evidence across the opening, middle game and late moves, a separate curve distinguishes levels 25–28 by how often competitive alternatives fall outside the shorter forecasts. Sparse records keep the pooled estimate. The upper limit is half a final gap above level 28. The fit centers the reference curve on its own players and adjusts the two classifier intercepts together so the bounded blend retains the mean of levels 25–28. Table selection stays on the calibrated ladder.

Each blend retains both the average rating and the variance between its component estimates. Disagreement raises the uncertainty of that individual game. The size of the effect comes from prediction errors on whole rounds held out in turn. For a given amount of disagreement, `uncertainty` is one standard deviation in Elo and scales with the inverse square root of `decisionCount`.

Measuring starts at level four with a broad prior. Performance variance includes a 40 Elo model mismatch term in quadrature. The update uses the average pairwise likelihood to account for the three results sharing one game. The existing `finish(_:against:)` remains available. Without any move evidence the initial update uses K = 64. From game six, K = 32 applies to the mean pairwise residual. The quality adjustment is capped at four Elo and half the size of that change. Shared first places have a floor of zero change.

## Neural opponents on iPhone

Link the local Swift package product `KadoNeural` in the iOS 27 app target alongside `KadoAI`. SwiftPM copies `Kado.aimodel`, `KadoTree.aimodel`, `KadoSpatial.aimodel` and the spatial parameter index from `Sources/KadoNeural` into `Kado_KadoNeural.bundle`. Keep this generated resource bundle in the target. No additional model copy step, Python runtime or network connection is needed.

The root view runs `ComputerEngine.prepare()` at utility priority across Home, Game and Result. `KadoNetwork.prepareAndServe(whenPoliciesReady:whenReady:)` makes levels 25–28 available before specializing the spatial model. The second registration shares those policies and adds levels 29 and 30. Model preparation stays off the main actor and decisions run at user-initiated priority. Leaving a game cancels its work. Entering the background also cancels preparation and serving. The foreground session gets a new identity so a late callback cannot mark the new models ready.

On iOS simulator SDKs without Core AI, Accelerate executes the same graph with the bundled model’s fused weights. The [conversion workflow](Training/README.md#core-ai) includes a hash-checked parameter index. The macOS tests compare both paths against the same held-out predictions. Device builds use Core AI and omit the simulator implementation.

Levels 25–30 wait up to two seconds for their own registration alongside their presentation delay. A timeout offers a retry. A model or inference failure keeps the search-only safety path. Use `Level.strongest` for the top of the ladder and `Level.strongestSearch` for the framework-independent reference player.

| Level | Elo | Search |
| --- | ---: | --- |
| 25 | 2,307 | Score up to 16 immediate positions before short rollouts |
| 26 | 2,357 | Combine immediate values with values after opponents reply |
| 27 | 2,421 | Back up four seats' predicted scores in a policy tree with up to 265 network inputs |
| 28 | 2,508 | Use the tree-trained checkpoint, calibrated priors and up to 497 network inputs |
| 29 | 2,564 | G01 with 512 visits on the default model |
| 30 | 2,624 | G01 with 4,096 visits and a seeded draw on each level-30 seat’s first placement |

Both levels use epoch six of the same 48-channel, four-block Float32 graph. The root evaluation is separate from the visit budget. A forced move needs neither. Both use max-n backup and sequential halving with up to sixteen root choices. Level 30 splits one to eight rows into contiguous groups across the CPU lanes, reassembles the predictions in input order and sends larger batches to the default model. Each decision owns and releases its own tree.

Each level-30 seat draws once, after finishing its first search with time left. Among the original root children that received at least 410 visits, keep those within 0.25 of the best mean value for the mover. Weight each by visits and a softmax at temperature 0.13. The draw uses its own stream derived from the turn seed, so cancellation and resume preserve the choice. All later turns use the plain search leader. Every new game gets a fresh seed. The original root noise and ordinary search budget are unchanged.

Level 26 scored 66.58% of pairwise points against level 24 in the [2,048-game integration recheck](Training/Results/README.md#integration-recheck-with-isolated-core-ai-calls), a +119.7 Elo advantage. The report preserves the original adoption study and includes the actual app archive comparison. All ratings through level 26 stay fixed. Levels 25–27 use the original weights. Only level 28 uses the new checkpoint.

### Live decisions and long searches

`ComputerEngine.thinking(in:level:seed:)` waits for registration when needed and returns the opponent’s sequence. Consume the sequence once. A snapshot supplies up to three legal moves, their relative strengths and work progress. The final `.decision` event alone commits the move. Cancel the consuming task when leaving play. The [integration example](THINKING.md) covers fast replies, buffering and presentation. The original `chooseMove(in:seed:)` remains available for unobserved decisions.

`Level.isLongThink` identifies the extended tier. Its work is fixed by node and playout counts, with a 10-second safety cap. The [long-think experiments](Training/Results/LONG_THINK.md) include the per-game scorecards, confidence intervals, latency, processor time, simulator checks and adoption decisions. The same bundle runs in the iOS simulator using a hash-checked Accelerate graph when the SDK lacks Core AI.

## Search-only opponents

Levels 1–20 retain their original seeded play and ratings from 800 to 1,991 Elo. Levels 21–24 estimate how much space each player can reach within four steps of their open corners. They account for territory opponents can occupy first and the routes a move closes to other colours.

The search starts each candidate with a greedy four-player game, then varies the replies using the same sample seeds across candidates. It plays to the final scores, ranks moves by pairwise results, score margin and the initial evaluation, then discards the lower half and doubles the number of new trials for the survivors. Each decision has its own bounded cache of replies. Once only one player can move, a separate search checks up to 4,096 placements for the best official score, including the last-piece bonus.

The original search-only fit used 1,280 games. The last column counts a tie as half a point and includes only direct comparisons with the level immediately below.

| Level | Elo | Gap ± standard error | Pieces left when rollouts start | Max candidates | Points vs previous |
| --- | ---: | ---: | ---: | ---: | ---: |
| 21 | 2,049 | +58 ± 9.8 | 10 | 3 | 59.6% |
| 22 | 2,113 | +64 ± 11.7 | 12 | 4 | 59.6% |
| 23 | 2,174 | +61 ± 12.7 | 14 | 8 | 61.5% |
| 24 | 2,245 | +71 ± 14.0 | 17 | 16 | 60.5% |

Level and inventory determine the search budget. With more than 400 legal placements the search considers at most eight candidates. Above 640 it takes the top two. The seed breaks close decisions and varies the simulated replies. The upper levels check cancellation and a monotonic deadline during search. The 185 ms cutoff leaves headroom for scheduling and cleanup inside the Mac’s 350 ms limit. A timeout returns the winner of the last complete batch, falling back to a legal move if the first batch did not finish. An interrupted search can therefore differ from one that runs to completion.

## Adaptive tables

Opponent offsets are in Elo and independent of colour. The app uses the closest measured level for each opponent, choosing the easier level on an exact tie. The opponent roles shuffle around the human in every game, including the blue welcome game. Use `SeatCycle(using: &random)` for a reproducible opening.

| Table | Rival | First other | Second other |
| --- | ---: | ---: | ---: |
| Normal | +85 | −31 | −210 |
| Relief | −20 | −130 | −220 |
| Welcome | −100 | −190 | −210 |

The normal and relief offsets apply through 2,421 Elo. Above this point the app interpolates each opponent’s target Elo between the [measured upper tables](Sources/KadoMatchmaking/UpperTables.swift) before selecting the nearest level. The normal rival stays stronger until the rating reaches 2,624. Above the ceiling the lineup stays fixed. The star identifies the featured rival when two opponents share the top level. See the [level 30 results](Training/Results/F2.md) and [reproduction steps](Training/Results/F2/REPRODUCE.md).

A new profile opens as blue at 980 Elo against levels 2, 1 and 1. Existing games retain their saved computer levels, colours and seeds through an update.

### Earlier search comparisons

In 256 separate games with three level-20 opponents, level 24 took first place 137 times outright and 27 times jointly. It won 566 of the 768 pairwise comparisons, tied 44 and lost 158, earning 76.56% of the available points.

During tuning, a wider search with up to 24 candidates earned 47.7% of the points against the 16-candidate version in 256 rotated games. Levels 20 and 23 occupied the other seats. The wider search fell short of the 40 Elo required for another step.

## Search-only decision time

The Release benchmark used the same 843 positions from 12 games for each level on an Apple M5 Max. Times cover one call to the public move API at a time, after the first legal list was generated. The benchmark verifies each returned move. All times are in milliseconds.

| Level | Mean | p95 | Max |
| --- | ---: | ---: | ---: |
| 21 | 0.16 | 0.74 | 2.54 |
| 22 | 0.51 | 2.24 | 13.24 |
| 23 | 3.57 | 12.91 | 117.67 |
| 24 | 18.41 | 66.58 | 185.07 |

Levels 21 and 22 start full-game search later and evaluate fewer moves than level 20. The territory evaluation gives them a strength gain even with shorter decisions.

## Build and test

```sh
swift build
swift test
swift test -c release
```

Release tests cover timed decisions, repeatability with 840 legal moves, 24 rotated tables of level 24 against three level-20 opponents and the bundled network. The activation tests check registration, cancellation and fallback.

The scheme includes Swift Testing application tests and XCUITests for input, resume, targeted save recovery, resignation and five consecutive completed games. Lease each simulator with Simlock before use. See `simlock instructions` for the destination and device-set flags.

## Debug launches

| Argument | Effect |
| --- | --- |
| `-reset-state` | Clear local games, profile, coaching progress, recovery copies and preferences |
| `-skip-coach` | Hide introductory prompts |
| `-fast` | Use the fast computer pace |
| `-reduce-motion` | Exercise the same in-app crossfades as Reduce Motion |
| `-motion-trace` | Record frame intervals, transitions and tactile requests in a per-launch JSONL file in the simulator app’s Caches directory |
| `-memory-trace` | Pair with `-motion-trace` for live and peak resident size, then live and peak physical footprint in bytes |
| `-turn-signposts` | Pair with `-motion-trace` to correlate input, artwork, feedback and reports. In the Turn category, `Save` measures work on the main thread and `Atomic write` measures encoding and replacement on the writer queue. |
| `-human-color green` | Fix the human in new games or isolated captures. Accepts blue, yellow, red or green. Resume preserves a saved match. |
| `-neural-table` | Two level-25 opponents and a level-26 rival |
| `-mixed-long-table` | Two level-27 opponents and a level-28 rival |
| `-long-think-table` | Three level-30 opponents |
| `-engine-trace` | Include registration, candidate counts, inference and turn times in the Debug log |
| `-seed 7039` | Fix the seed of the next new game |
| `-hold-reply` | Hold the first computed reply in a seeded computer opening until a hurry tap |
| `-scenario NAME` | Replay an isolated capture without altering the player’s save |
| `-run-scenario` | Let isolated scenarios play at normal pacing without polling from a test runner. Continue computer turns or confirm a legal preview after a second. Use `opening` for a fresh five-square V and `precise`, `last-turn` or `before-pass` for a move from the recorded game. |

Use `-scenario opening -human-color green -long-think-table` for three maximum-strength replies immediately after launch. For an isolated colour-specific capture, use `-scenario midgame -human-color yellow`. Filter the unified log by subsystem `Kado` and category `Neural` to see readiness, accepted prediction counts, fallback, decision time and the time from turn start to save. A forced placement or unopposed finish can need zero predictions. A decision can also run out of time for a new batch. Only Debug builds include this trace.

Available scenarios are `home`, `opening`, `last-turn`, `before-pass`, `runner-up`, `planned`, `second-turn`, `midgame`, `dragging-preview`, `precise`, `thinking`, `out-of-moves`, `first-result`, `result-win`, `final-board`, `home-progress`, `resume`, `instructions`, `settings`, `privacy` and `damaged-save`. The last scenario removes the record from a temporary copy of the resume example. `thinking`, `planned` and `out-of-moves` hold a computed reply after search. `last-turn` and `before-pass` prepare a legal move from the capture records. Use red for a second-place finish or blue for a win in `last-turn`. Tap to hurry, use Home and Resume or skip after the human passes. The capture library is excluded from Release.

Regenerate all three icons from the repository root with `swiftc App/Kado/Design/TileContour.swift App/Tools/GenerateIcon.swift -o /tmp/kado-icon && /tmp/kado-icon`.

## Calibration

Run `swift run -c release KadoCalibration` from the package root. The default uses seed 20261218 and 64 rounds. Each round pairs level 30 with two level-29 anchors and a sampled fourth opponent. The lineup rotates through every seat. Set `KADO_SKILL_WORKERS` to limit simultaneous games to one through four.

The Bradley–Terry fit keeps levels 1–29 fixed, gives half a point for a tied comparison and estimates uncertainty by game. The calibration command replaces `Sources/KadoMatchmaking/Calibrated.swift` atomically only when every new step reaches 50 Elo and its 95% lower limit exceeds 25. It preserves the checked-in offsets. Use the separate `neural gate` schedule and timing check before adopting a new level.

The original neural ratings came from the seven-candidate experiment in the [training guide](Training/README.md). Append one of these argument lists to `swift run -c release KadoCalibration` to reproduce an experiment.

| Arguments | Effect |
| --- | --- |
| `calibrate 80 20261218` | Fit 80 rounds and write the upper ratings if the gaps qualify |
| `rate 8 42` | Fit eight rounds and print adjacent comparisons without writing files |
| `duel 64 71399` | Rotate the top player against three level-29 players for 256 games |
| `neural gate 256 271121 compactTree 26` | Run the 1,024-game adoption test with levels 1–26 fixed |
| `neural --model Sources/KadoNeural/KadoTree.aimodel gate 256 91852027 guidedTree 27` | Run the 1,024-game test of level 28 with levels 1–27 fixed |
| `neural benchmark 6 260403 27 28` | Measure wall time, process CPU time and inference work on 411 boards |
| `neural seats 192 271124 27 27 27 27` | Measure the blue seat against three equally strong rivals |
| `benchmark 12 42` | Time all levels on the same positions, alternating mixed games with levels 17–20 |
| `table normal 29 24 42` | Emit 24 games of scores and seeds for the deployed level-29 table across all four seats |
| `table normal 29 24 42 30 29 26` | Measure a proposed lineup with the same deals and seeds |
| `validate 4096 42` | Check the current tables with 4,096 games per proxy and mode |
| `tune 8192 20261229` | Fit the starting grid on exact ratings for all modes |
| `refine-normal 1024 20270105` | Complete the normal fit at and between anchors, preserving the two other modes |
| `validate 8192 20270106` | Verify all three modes against the six calibration levels |
| `ceiling 192 20261230` | Compare nine capped lineups with a level-30 proxy and rival |
| `validate-ceiling 512 20270103` | Check both selected ceiling tables with 128 games per human colour |
| `validate-ladder 256 20270111` | Check all 30 anchors and all modes with the final ceiling choices |

### Refit and validate skill after a ladder change

The [skill validation](SKILL_VALIDATION.md) covers the original 28 levels. Version 2.2 keeps that move-quality mapping and level 24 analyser. The level and table studies above measure opponent strength and placement rates separately.

Run the following from the package root. Each generation step updates Swift source, so rebuild before using its output.

```sh
swift run -c release KadoCalibration fit-skill 256 20261228
swift run -c release KadoCalibration validate-live 10 20270115
swift run -c release KadoCalibration measure-live 20 20270117
```

- `fit-skill` seats every level in every colour in each round. One round in three shuffles the full ladder. The other two mix the players on either side of each four-level boundary to keep opponents nearby. It scores the decisions of all four players separately, holds out entire rounds and writes `Sources/KadoMatchmaking/CalibratedPerformance.swift`. Set `KADO_FIT_EXPORT` to a file path to retain training observations.
- The two checks compare paired profiles on the same dealt seats and game seeds. The adaptive player uses both decisions and results. The control uses results alone. Both select opponents independently. The main check measures 25 games per profile, the repeat stops after five. Normal-table counts use games 6–25 and exclude relief. A shared first or second counts toward the respective placement.
- Both simulations enforce the real 250 ms decision deadline. A timeout may be retried once with a shared 375 ms Mac allowance, corresponding to 1.5 seconds at the fourfold phone estimate. The app runs the same recovery logic. Set `KADO_SKILL_RESULTS` to a file path to export per-game errors, seats, normal scores and retry counts.
- Each repetition includes a regular player and three variants. The lapse variant sometimes drops about 320 Elo for two turns. Others favor bigger pieces or a shorter opening reach. Each variant has a separate rotated reference fit of at least 32 rounds, increasing to 16 rounds per repetition. No variant enters training.
- `validate-skill` and `validate-measuring` run the corresponding offline comparisons. `benchmark-skill` times individual decisions serially with the public deadline. See [deadline results](SKILL_VALIDATION.md#convergence-with-deadlines).

Skill commands use at most four game workers and four corresponding prewarmed Core AI function pairs. Set `KADO_SKILL_WORKERS` to a value from 1 to 4 to reduce both counts. Each game searches its candidates serially. Offline proxies finish their fixed search plans without the 185 ms cutoff. Fitting and the two original validation modes disable the analysis deadline. An unavailable network or incomplete inference fails the run so a fallback move cannot be attributed to a neural policy.

### Swap the evaluator

Fitting, benchmark and offline validation commands accept an optional analyser ID after the seed. The default is `territory-playout-v1`. To exercise the alternative static evaluator, run `swift run -c release KadoCalibration fit-skill 256 20261228 territory-v1`, then pass `territory-v1` to validation and timing. Each fit replaces the compiled mapping. Run the default fit again to restore it.

To use a future neural evaluator, construct a `MoveAnalyser` with a unique versioned identifier and an async, sendable closure. Return `MoveEvaluation(values:)` with one finite, higher-is-better score in the order of `decision.legalMoves`. An optional `forecastOrder` lists distinct candidate indices from best to worst. Scores should have a spread below 0.1 only when the choices are effectively equivalent. Use `decision.checkCancellation()` between batches.

Register the same analyser in `RunOptions.analysers` in `Sources/KadoCalibration/Command.swift`. Refit and validate with that identifier, then call `analyser.analyze(move, in: before)` in the app. `GamePerformance.analyserID` identifies the compiled fit. Validation rejects an incompatible analyser. Saved decisions with a missing or different ID are ignored, so replay their pre-move positions to include them. Existing player profiles retain their progress.
