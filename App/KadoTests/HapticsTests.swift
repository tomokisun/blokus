import CoreHaptics
import KadoRules
import Testing

@testable import Kado

@MainActor
struct HapticsTests {
  private final class Recorder: HapticOutput {
    var prepared: [HapticMode] = []
    var playing = false
    var requested = [HapticScore]()
    var stopped = 0

    func prepare(mode: HapticMode, inGame: Bool) {
      prepared.append(mode)
      playing = inGame
    }

    func play(_ score: HapticScore, replacing: Bool) { requested.append(score) }
    func stop() { stopped += 1 }
  }

  @Test func backgroundingAndOffStopOutputAndNeverQueueALateImpact() {
    let recorder = Recorder()
    let haptics = Haptics(output: recorder)
    haptics.configure(.full, active: true, inGame: true)
    #expect(recorder.playing)
    #expect(haptics.play(.snap) == .start)
    #expect(haptics.play(.place, cells: 5) == .replace)
    #expect(haptics.play(.cell) == .merged)
    haptics.configure(.full, active: false, inGame: true)
    #expect(haptics.play(.win) == .muted)
    haptics.configure(.off, active: true, inGame: false)
    #expect(haptics.play(.touchDown) == .muted)
    haptics.configure(.subtle, active: true, inGame: false)
    #expect(!recorder.playing)
    #expect(haptics.play(.setting) == .start)
    #expect(recorder.prepared == [.full, .subtle])
    #expect(recorder.requested == [.init(.snap), .init(.place, cells: 5), .init(.setting)])
    #expect(recorder.stopped == 2)
  }

  @Test func aConfirmedMoveUsesTheActualNumberOfCellsAndLeavingCancelsDelayedHints() async throws {
    let output = Recorder()
    let feel = Haptics(output: output)
    let model = GameModel(store: .temporary, seed: 321, haptics: feel)
    model.syncHaptics()
    model.play()
    let match = try #require(model.match)
    let draft = model.draft
    draft.select(.l4, in: match.board)
    draft.rotate(in: match.board)
    draft.cycle(match.options, side: 360)
    draft.commit(to: model, side: 360)
    #expect(output.requested.contains(.init(.lift)))
    #expect(output.requested.contains(.init(.rotate)))
    #expect(!output.requested.contains(.init(.place, cells: 4)))
    let played = try #require(model.match?.history.last)
    model.displayLanding(played)
    model.displayLanding(played)
    #expect(output.requested.last == .init(.place, cells: 4))
    #expect(output.requested.filter { $0.cue == .place }.count == 1)
    model.home()
    try await Task.sleep(for: .milliseconds(Rhythm.lesson + 20))
    #expect(!output.requested.contains(.init(.lesson)))
    model.preferences.haptics = .off
    let calls = output.requested.count
    model.play()
    model.hurry()
    model.home()
    #expect(output.requested.count == calls)
  }

  #if DEBUG
    @Test func theTraceMatchesMotionFramesAndRetainsBothSuppressedAndRenderedPatterns() async throws
    {
      let stream = AsyncStream<MotionEvent>.makeStream()
      let trace = MotionTrace(recording: stream.continuation)
      let output = Recorder()
      let engine = Haptics(output: output)
      engine.trace = trace
      engine.configure(.subtle, active: true, inGame: true)
      trace.mark("settle", .settle)
      engine.play(.place, cells: 5)
      engine.play(.cell)
      engine.play(.place, cells: 5)
      engine.configure(.off, active: true, inGame: true)
      engine.play(.flip)
      stream.continuation.finish()

      var rows = [MotionEvent]()
      for await row in stream.stream { rows.append(row) }
      try #require(rows.count == 5)
      #expect(rows.map(\.event) == ["settle", "place", "cell", "place", "flip"])
      #expect(rows.compactMap(\.policy) == ["start", "merged", "throttled", "muted"])
      #expect(rows[1].frame == rows[0].frame)
      #expect(rows[1].motion == rows[0].motion)
      #expect(rows[1].gain == HapticMode.subtle.gain)
      #expect(rows[1].pattern?.dropFirst(2).map(\.offset) == (0..<4).map(Rhythm.ripple))
      #expect(rows[4].gain == 0)
      #expect(rows[4].pattern?.count == 2)
      #expect(rows.map(\.time) == rows.map(\.time).sorted())
      #expect(rows.compactMap(\.dispatchMS).allSatisfy { $0.isFinite && $0 >= 0 })
      #expect(output.requested == [.init(.place, cells: 5)])
    }
  #endif

  @Test func everyActivePatternCompilesWithCoreHaptics() throws {
    for score in HapticScore.all {
      for mode in [HapticMode.full, .subtle] {
        let pattern = try score.pattern(for: mode)
        #expect(pattern.duration.isFinite)
      }
    }
  }
}
