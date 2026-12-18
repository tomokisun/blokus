# Computer turn reports

The app's `ComputerEngine` can forward a single decision to `KadoAI`.

```swift
import KadoAI
import KadoRules

extension ComputerEngine {
  static func thinking(in position: Position, level: Level, seed: UInt64) -> ThinkingSequence {
    Opponent(level: level).thinking(in: position, seed: seed)
  }
}
```

Consume this sequence once in the cancellable turn driver. It runs the same search as `chooseMove`, so do not call both for a turn.

```swift
let events = ComputerEngine.thinking(in: position, level: level, seed: seed)
for try await event in events {
  try Task.checkCancellation()
  switch event {
  case .snapshot(let snapshot):
    showCandidates(snapshot.candidates, progress: snapshot.progress)
  case .decision(let move):
    return move
  }
}
throw CancellationError()
```

- A `ThinkingSnapshot` contains up to three `ThinkingCandidate` values in descending order. Each `move` is a legal root placement. `strength` is 1 for a leader and falls with the score gap. Use it for opacity. It does not estimate win probability.
- `progress` counts completed work such as evaluated replies, neural positions and playouts. It is monotone in 0…1. `ThinkingEvent.progress` is 1 for the terminal decision.
- An active turn yields a snapshot even for an instant decision. Snapshots are at least 100 ms apart. The long-search branch also coalesces a backlog when the consuming actor resumes after a slow frame. A slow consumer keeps the latest two events, so it can still receive a snapshot followed by the final move. Render or replay these at the desired pace and honour Reduce Motion in the app. Speed controls can shorten presentation without touching the calculation.
- The single `.decision(Move?)` event is authoritative and bypasses throttling. A finished position yields only `.decision(nil)`. A cancelled task should clear its preview without applying a move.
- The first iterator request starts the off-actor search. Dropping the iterator or cancelling the consumer stops the producer. Calling `chooseMove` directly creates no reporting task, buffer or presentation rankings.
- Use `level.isLongThink` to identify extended levels after merging the long-search branch. Keep the existing root-level neural session running. A warm session and the same initial position, seed and work budget are needed to compare like decisions. Real-time safety cutoffs can interrupt work under heavy load.

### Long-turn integration

After merging the long-search branch, `Level.isLongThink` identifies the extended budgets. Keep the same launch task and the same sequence consumer for every level. A board tap can finish the presentation delay while the decision task continues. Dismissing the match cancels that task.

The package supplies a Debug-only `ComputerTable.longThinkTable`. The app can add this line to the existing Debug scenario parser before starting a new match.

```swift
if arguments.contains("-long-think-table") { model.tableOverride = .longThinkTable }
```

A persisted match keeps its original table. The [simulator probe](Training/Simulator/prepare.py) also creates its temporary midgame fixture with that table, so a resume test exercises the extended search immediately.
