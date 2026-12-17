# Kado

Offline four-player corner placement on a 20×20 board. This Swift 6.2 package targets iOS 26 and macOS 26 and has no external dependencies. The app target is separate.

- **KadoRules** owns piece geometry, legal moves, forced passes, scoring and replay. Rows run down from zero. Blue opens at (19, 0), followed by yellow, red and green.
- **KadoAI** provides 24 seeded levels. `try await Opponent(level: level).chooseMove(in: position, seed: seed)` runs off the main actor, throws on cancellation and returns `nil` at game end.
- **KadoMatchmaking** supplies `PlayerProfile`, its `nextTable` and calibrated Elo values. Red is the rival. The first five games use K = 64, then 32, applied to the mean of three pairwise residuals.
- **KadoCalibration** fits the upper levels by four-player self-play on macOS. Tuning the three tables is a separate command.

## Game lifecycle

1. Start with `Game()` and keep `profile.nextTable` for the whole game. Use `position.turn`, `position[player]` and `position.playablePieces(for:)` for the board and tray.
2. A move's origin is the top-left of its oriented bounding box. Preview with `position.assistedMove(near:)` and commit with `try game.play(move)`. Passes happen automatically.
3. Save `game.record`, the table, the profile and the game seed. Restore with `try Game(record: record)`. Use the game seed plus the move count for each decision. Keep display delays in the app.
4. When `position.finalScores` is available, call `profile.finish(scores, against: table)` once. A resignation uses `profile.resign(against: table)`.

## Opponents

Levels 1–20 retain their original seeded play and ratings from 800 to 1,991 Elo. Levels 21–24 estimate how much space each player can reach within four steps of their open corners. They account for territory opponents can occupy first and the routes a move closes to other colours.

The search starts each candidate with a greedy four-player game, then varies the replies using the same sample seeds across candidates. It plays to the final scores, ranks moves by pairwise results, score margin and the initial evaluation, then discards the lower half and doubles the number of new trials for the survivors. Each decision has its own bounded cache of replies. Once only one player can move, a separate search checks up to 4,096 placements for the best official score, including the last-piece bonus.

The checked-in fit used 1,280 games. The last column counts a tie as half a point and includes only direct comparisons with the level immediately below.

| Level | Elo | Gap ± standard error | Pieces left when rollouts start | Max candidates | Points vs previous |
| --- | ---: | ---: | ---: | ---: | ---: |
| 21 | 2,049 | +58 ± 9.8 | 10 | 3 | 59.6% |
| 22 | 2,113 | +64 ± 11.7 | 12 | 4 | 59.6% |
| 23 | 2,174 | +61 ± 12.7 | 14 | 8 | 61.5% |
| 24 | 2,245 | +71 ± 14.0 | 17 | 16 | 60.5% |

Level and inventory determine the search budget. With more than 400 legal placements the search considers at most eight candidates. Above 640 it takes the top two. The seed breaks close decisions and varies the simulated replies. The upper levels check cancellation and a monotonic deadline during search. The 185 ms cutoff leaves headroom for scheduling and cleanup inside the Mac’s 350 ms limit. A timeout returns the winner of the last complete batch, falling back to a legal move if the first batch did not finish. An interrupted search can therefore differ from one that runs to completion.

The normal table still selects the nearest levels at +135 Elo for red, −20 for yellow and −105 for green. Red stays above the player until the player reaches the highest rating. The relief and welcome offsets are unchanged.

In 256 separate games with three level-20 opponents, level 24 took first place 137 times outright and 27 times jointly. It won 566 of the 768 pairwise comparisons, tied 44 and lost 158, earning 76.56% of the available points.

During tuning, a wider search with up to 24 candidates earned 47.7% of the points against the 16-candidate version in 256 rotated games. Levels 20 and 23 occupied the other seats. The wider search fell short of the 40 Elo required for another step.

## Decision time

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

Release tests include timed decisions across a full game, a repeatability check with 840 legal moves and 24 rotated tables of the strongest player against three level-20 opponents.

## Calibration

Run `swift run -c release KadoCalibration` from the package root. The default uses seed 20261218 and 64 rounds. Each round pairs each new level with its predecessor, level 20 and a sampled fourth opponent. Each lineup rotates through all four seats. Self-play runs at most 12 games concurrently with serial search inside each game.

The Bradley–Terry fit holds all 20 original ratings fixed, scores a tied comparison as half a point and estimates uncertainty by game. It replaces `Sources/KadoMatchmaking/Calibrated.swift` atomically only when every new gap reaches 40 Elo and exceeds 1.96 standard errors. It preserves the checked-in offsets.

Append one of these argument lists to `swift run -c release KadoCalibration`. The last number is the seed.

| Arguments | Effect |
| --- | --- |
| `calibrate 80 20261218` | Fit 1,280 games and write the upper ratings if the gaps qualify |
| `rate 8 42` | Fit eight rounds and print adjacent comparisons without writing files |
| `duel 64 71399` | Rotate one top-level player against three level-20 players for 256 games |
| `benchmark 12 42` | Time all levels on the same positions, alternating mixed games with levels 17–20 |
| `validate 4096 42` | Check the current tables with 4,096 games per proxy and mode |
| `tune 4096 20261218` | Explicitly retune the offsets, validate per proxy and write the results |
