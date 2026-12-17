# Kado

Offline four-player corner placement on a 20×20 board. This Swift 6.2 package targets iOS 26 and macOS 26 and has no external dependencies. The app target is separate.

- **KadoRules** owns piece geometry, legal moves, forced passes, scoring and replay. Rows run down from zero. Blue opens at (19, 0), followed by yellow, red and green.
- **KadoAI** provides seeded levels and move analysis. `try await Opponent(level: level).chooseMove(in: position, seed: seed)` runs off the main actor, throws on cancellation and returns `nil` at game end.
- **KadoMatchmaking** supplies `PlayerProfile`, its `nextTable`, calibrated Elo values and `GamePerformance`. Red is the rival. The first five games measure skill.
- **KadoCalibration** runs parallel self-play, fits ratings and tunes the three tables on macOS.

## Game lifecycle

1. Start with `Game()` and keep `profile.nextTable` for the whole game. Use `position.turn`, `position[player]` and `position.playablePieces(for:)` for the board and tray.
2. A move's origin is the top-left of its oriented bounding box. Preview with `position.assistedMove(near:)` and commit with `try game.play(move)`. Passes happen automatically.
3. Save `game.record`, the table, the profile and the game seed. Restore with `try Game(record: record)`. Use the game seed plus the move count for each decision. Keep display delays in the app.
4. When `position.finalScores` is available, call `profile.finish(scores, against: table, analyses: completed)` once. A resignation uses `profile.resign(against: table)`.

## Measuring skill

Capture the position immediately before each blue move. After the move succeeds, start a task alongside the computer turns. Keep the task handle with the active game.

```swift
let before = game.position
try game.play(move)
let task = Task(priority: .utility) {
  try await MoveAnalysis.analyze(move, in: before)
}
```

Collect successful results for this game as they arrive. Never await pending analyses on the play or result path. Cancel outstanding tasks when leaving the game and ignore late completions from a different game. The analyser runs off the main actor and checks cancellation and a 150 ms deadline. A deadline miss throws `MoveAnalysis.AnalysisError.deadlineExceeded`. Save completed analyses with the in-progress record or replay the record to reanalyse missing decisions. Each blue turn counts at most once, regardless of completion order.

Display `profile.measuringProgress` out of `PlayerProfile.measuringGames` while `profile.shownRating` is nil. After game five, display `shownRating` and `profile.lastChange?.delta`. The returned `RatingChange` contains the placement, previous estimate and current estimate. Use `profile.nextTable` for the next game. It uses `ratingEstimate` even while the number is hidden. Old JSON retains its rating, history and streak. Games already played count towards measuring.

The reference evaluates every legal placement at full strength. It reports the fraction of alternatives no better than the choice, the gap to the best in population standard deviations, legal count and phase. It checks agreement with deterministic reply search for the first eight turns, with up to 16 candidates. Decisions with at most three choices or a standard deviation below 0.1 are forced. `GamePerformance(analyses:)` excludes them and returns nil without usable evidence.

The fitted curve uses weighted mean rank, capped log rank and retained value separately for the first eight decisions and the endgame. Small choice sets carry less weight. The agreement rate and its square capture repeated matches with reply search. Nonnegative ridge coefficients and pooled, increasing calibration points keep the mapping monotone. Whole rounds are held out in turn to estimate variance. `uncertainty` is one standard deviation in Elo and scales with the inverse square root of `decisionCount`.

Clipping every strong game at the highest calibrated Elo biases estimates downwards at the top. The curve extends the trend of the last four calibration points by at most half the final Elo gap. Table selection always stays within the calibrated levels.

Measuring starts at level four with a broad prior. Performance variance includes a 40 Elo model mismatch term in quadrature. The update uses the average pairwise likelihood to account for the three results sharing one game. The existing `finish(_:against:)` remains available. Without any move evidence the initial update uses K = 64. From game six, K = 32 applies to the mean pairwise residual. The quality adjustment is capped at four Elo and half the size of that change. Shared first places have a floor of zero change.

## Build and test

```sh
swift build
swift test
swift test -c release
```

## Calibration

Run `swift run -c release KadoCalibration` from the package root. The default uses seed 20261218 and 64 rounds of mixed tables with four seat rotations. It fits pairwise Bradley–Terry ratings anchored at 800, measures adjacent gap uncertainty by game, tunes offsets using six blue-seat proxies and reports results on fresh seeds. It atomically replaces `Sources/KadoMatchmaking/Calibrated.swift`.

For separate runs, append one of the following to `swift run -c release KadoCalibration`. The last number is the seed.

| Arguments | Effect |
| --- | --- |
| `rate 8 42` | Fit eight rounds without writing files |
| `tune 4096 20261218` | Retune the checked-in scale, validate per proxy and write offsets |
| `validate 4096 42` | Check the current tables with 4,096 games per proxy and mode |
| `benchmark 40 42` | Time legal lists and serial decisions at every level on the same 40 games |

### Refit and validate skill after a ladder change

See the [validation results](SKILL_VALIDATION.md) for timing, held-out bias, convergence by game and normal-table rates by level.

Once the updated calibrated ratings are in place, run these commands from the package root in order. The second invocation rebuilds with the newly generated Swift source.

```sh
swift run -c release KadoCalibration fit-skill 256 20261218
swift run -c release KadoCalibration validate-skill 16 20261219
swift run -c release KadoCalibration benchmark-skill 10 602
```

- `fit-skill` rotates mixed quartets so every calibrated level plays blue in every round. It fits only the regular computer policies and atomically replaces `Sources/KadoMatchmaking/CalibratedPerformance.swift`. Use at least two rounds for cross-validation.
- `validate-skill` uses the requested number of new profiles per level and style. In half of its games, the lapse variant plays two adjacent turns at the closest level to 320 Elo below its base. The other variants compare two seeded choices and favor a larger piece for the first ten moves or a shorter reach for the first four. Each variant's reference Elo is independently fitted against fixed ladder opponents across all four seats using 16 rounds per repetition, with a minimum of 32 rounds. Its reported standard error clusters results by game. No variant contributes to the performance fit.
- Each run plays 25 games. Both systems play their own selected tables using paired game seeds. The results-only profile receives no analyses. The report includes signed performance bias and standard deviation, median and 80th percentile absolute rating errors, and the share within 75 Elo. It checks the 80% target after game three and counts repeated swings outside both sides of that band. Normal-table rates use games 6–25, excluding relief and counting shared places.
- `benchmark-skill` times blue decisions serially across the ladder using the public deadline. It reports misses and includes their elapsed time. Offline fitting and validation complete every analysis without a deadline so load cannot change the data. Skill commands use at most six concurrent games and search each game serially.
