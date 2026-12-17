# Kado

Offline four-player corner placement on a 20×20 board. This Swift 6.2 package targets iOS 26 and macOS 26 and has no external dependencies. Open `App/Kado.xcodeproj` and use the shared `Kado` scheme for the iPhone app.

- **KadoRules** owns piece geometry, legal moves, forced passes, scoring and replay. Rows run down from zero. Blue opens at (19, 0), followed by yellow, red and green.
- **KadoAI** provides 20 seeded levels. `try await Opponent(level: level).chooseMove(in: position, seed: seed)` runs off the main actor, throws on cancellation and returns `nil` at game end.
- **KadoMatchmaking** supplies `PlayerProfile`, its `nextTable` and calibrated Elo values. Red is the rival. The first five games use K = 64, then 32, applied to the mean of three pairwise residuals.
- **KadoCalibration** runs parallel self-play, fits ratings and tunes the three tables on macOS.

## Game lifecycle

1. Start with `Game()` and keep `profile.nextTable` for the whole game. Use `position.turn`, `position[player]` and `position.playablePieces(for:)` for the board and tray.
2. A move's origin is the top-left of its oriented bounding box. Preview with `position.assistedMove(near:)` and commit with `try game.play(move)`. Passes happen automatically.
3. Save `game.record`, the table, the profile and the game seed. Restore with `try Game(record: record)`. Use the game seed plus the move count for each decision. Keep display delays in the app.
4. When `position.finalScores` is available, call `profile.finish(scores, against: table)` once. A resignation uses `profile.resign(against: table)`.

## Build and test

```sh
swift build
swift test
```

The scheme includes Swift Testing application tests and XCUITests for input, resume, resignation and a full match. Lease each simulator with Simlock before use. See `simlock instructions` for the destination and device-set flags.

## Debug launches

| Argument | Effect |
| --- | --- |
| `-reset-state` | Clear the local game, profile and preferences |
| `-skip-coach` | Hide introductory prompts |
| `-fast` | Use the fast computer pace |
| `-seed 7039` | Fix the seed of the next new game |
| `-scenario NAME` | Replay a capture in memory without altering the player’s save |

Available scenarios are `opening`, `midgame`, `dragging-preview`, `precise`, `thinking`, `out-of-moves`, `result-win`, `home-progress`, `resume`, `instructions`, `settings` and `privacy`. Computer turns pause for capture in `thinking` and `out-of-moves`. Use Home and Resume to continue, or Skip after blue passes. The capture library is excluded from Release.

Regenerate all three icons from the repository root with `swiftc App/Kado/Design/TileContour.swift App/Tools/GenerateIcon.swift -o /tmp/kado-icon && /tmp/kado-icon`.

## Calibration

Run `swift run -c release KadoCalibration` from the package root. The default uses seed 20261218 and 64 rounds of mixed tables with four seat rotations. It fits pairwise Bradley–Terry ratings anchored at 800, measures adjacent gap uncertainty by game, tunes offsets using six blue-seat proxies and reports results on fresh seeds. It atomically replaces `Sources/KadoMatchmaking/Calibrated.swift`.

For separate runs, append one of the following to `swift run -c release KadoCalibration`. The last number is the seed.

| Arguments | Effect |
| --- | --- |
| `rate 8 42` | Fit eight rounds without writing files |
| `tune 4096 20261218` | Retune the checked-in scale, validate per proxy and write offsets |
| `validate 4096 42` | Check the current tables with 4,096 games per proxy and mode |
| `benchmark 40 42` | Time legal lists and serial decisions at every level on the same 40 games |
