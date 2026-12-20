# Computer turn reports

`ComputerEngine.choose(in:level:seed:observe:)` consumes one `ThinkingSequence` per turn for all 30 levels. Only its final decision advances the canonical position. A caller that wants the events directly can use the same entry point as the engine.

```swift
let events = try await ComputerEngine.thinking(in: position, level: level, seed: seed)
for try await event in events {
  try Task.checkCancellation()
  switch event {
  case .snapshot(let snapshot):
    let visible = snapshot.viewed(from: perspective)
    showCandidates(visible.candidates, progress: visible.progress)
  case .decision(let move):
    return move
  }
}
throw CancellationError()
```

Each `ThinkingSnapshot` carries up to three legal moves in descending order. The leading strength is 1. Lower strengths reflect score gaps. Use these for visual emphasis. The work fraction increases from zero to one as the search evaluates replies, neural positions or playouts. It does not predict elapsed time or win probability.

The first request starts the off-actor search. The sequence coalesces updates at the producer and consumer, at least 100 ms apart, with room for a snapshot and the final decision. An instant move still has a snapshot. The decision bypasses throttling. Finished games yield only `.decision(nil)`. Cancelling the consumer or dropping its iterator stops the producer.

## Presentation handoff

`GameModel.thinking` identifies the acting player. During that turn, `GameModel.thinkingSnapshot` contains candidates already transformed to the human's view. Render those coordinates directly. The model clears them on interruption and commitment. The display delay and the search start together. Hurrying only shortens the display delay. During longer searches the ring appears after 160 ms and the leading ghost gains opacity as visits accumulate. It stays translucent until the decision.

The root task prewarms three graphs and stays alive through navigation. A level with `requiresSpatialModel` waits for the second registration. Other neural turns can use the original two graphs immediately after the first registration. Going to the background cancels both the search and the inference service. Returning to play restarts an interrupted turn using its saved board and seed. A wait interrupted by navigation never cancels model preparation. `Level.isLongThink` marks the extended budgets. Compare observed and direct decisions with the same available model, position, seed and work budget. A real-time safety cutoff may shorten the work.

## Verification

Use `-scenario opening -human-color green -long-think-table` to put three level-30 opponents ahead of the human. `-mixed-long-table` supplies two level-27 opponents and a level-28 rival. The Debug trace records progress, candidate count, evaluated positions, fallback and committed seat. Resuming an existing match preserves the original seats.

`ThinkingFlowTests` checks all levels with and without observation. `ThinkingParityTests` exercises the same policies on additional positions and all four long levels on a board with over 800 legal moves. The [original performance probe](Training/Simulator/prepare.py) uses the historical client from the adoption study.
