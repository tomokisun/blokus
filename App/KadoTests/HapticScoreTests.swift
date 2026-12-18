import Testing

@testable import Kado

struct HapticScoreTests {
  @Test(arguments: HapticScore.all)
  func cuesHaveFiniteEnvelopesAndCannotStartTwiceInTheSameFrame(_ score: HapticScore) {
    #expect(score.pulses.first?.offset == 0)
    #expect(score.busyTime <= 500)
    #expect(
      score.pulses.allSatisfy {
        $0.intensity > 0 && $0.intensity <= 1 && (0...1).contains($0.sharpness)
          && $0.duration <= 150
      })
    #expect(
      zip(score.pulses, score.pulses.dropFirst()).allSatisfy {
        $0.offset + $0.duration < $1.offset
      })
    var mixer = HapticMixer()
    #expect(mixer.request(score, at: 0, mode: .off) == .muted)
    #expect(mixer.request(score, at: 0, mode: .subtle) == .start)
    #expect(mixer.request(score, at: 1, mode: .full) == .throttled)
    #expect(mixer.request(score, at: 600, mode: .full) == .start)
  }

  @Test func highFrequencyContactsNeverPileUpOrCoverARealPlacement() {
    var mixer = HapticMixer()
    let ticks = (0...100).filter { mixer.request(.init(.cell), at: $0, mode: .full) == .start }
    #expect(ticks == [0, 46, 92])
    #expect(mixer.request(.init(.snap), at: 97, mode: .full) == .replace)
    #expect(mixer.request(.init(.place, cells: 5), at: 101, mode: .full) == .replace)
    #expect(mixer.request(.init(.candidate), at: 200, mode: .full) == .merged)
    #expect(mixer.request(.init(.candidate), at: 365, mode: .full) == .start)
    #expect(mixer.request(.init(.candidate), at: 545, mode: .full) == .throttled)
  }

  @Test func theScoreSharesEveryVisualBeatWithTheBoard() {
    #expect(
      HapticScore(.board).pulses.dropFirst().map(\.offset) == (0..<4).map(Rhythm.openingCorner))
    #expect(HapticScore(.rotate).pulses.count == 1)
    #expect(HapticScore(.flip).pulses.count == 2)
    for size in 1...5 {
      let placement = HapticScore(.place, cells: size)
      #expect(placement.pulses.dropFirst(2).map(\.offset) == (0..<(size - 1)).map(Rhythm.ripple))
    }
    #expect(
      HapticScore(.win).pulses.map(\.intensity)
        == HapticScore(.win).pulses.map(\.intensity).sorted())
  }
}
