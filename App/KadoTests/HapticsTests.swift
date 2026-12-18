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

  @Test func everyActivePatternCompilesWithCoreHaptics() throws {
    for score in HapticScore.all {
      for mode in [HapticMode.full, .subtle] {
        let pattern = try score.pattern(for: mode)
        #expect(pattern.duration.isFinite)
      }
    }
  }
}
