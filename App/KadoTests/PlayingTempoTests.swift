import Foundation
import Testing

@testable import Kado

struct PlayingTempoTests {
  @Test func aTurnCountsOnlyTimeSpentActivelyPlaying() {
    var clock = TurnClock()
    let t = ContinuousClock.now
    clock.running(true, at: t)
    clock.running(true, at: t + .seconds(1))
    clock.running(false, at: t + .seconds(3))
    clock.running(false, at: t + .seconds(100))
    clock.running(true, at: t + .seconds(107))
    #expect(clock.finish(at: t + .seconds(109)) == .seconds(5))
    #expect(clock.finish(at: t + .seconds(170)) == .zero)
  }

  @Test func theSameLearningStaysFollowableOnEitherBaseSpeedAndNeverOverridesHurryOrPlayout() throws
  {
    var tempo = PlayingTempo()
    for speed in ComputerSpeed.allCases {
      #expect(tempo.interval(for: speed) == speed.interval)
    }
    tempo.record(.seconds(61))
    tempo.record(.zero)
    #expect(tempo == PlayingTempo())
    for _ in 0..<30 { tempo.record(.seconds(12)) }
    #expect(tempo.interval(for: .normal) == .milliseconds(1360))
    #expect(tempo.interval(for: .fast) == .milliseconds(440))
    let data = try JSONEncoder().encode(tempo)
    var learned = try JSONDecoder().decode(PlayingTempo.self, from: data)
    #expect(learned == tempo)
    let slow = TurnPace(
      speed: .normal, rival: true, hurrying: false, playingOut: false, tempo: learned)
    #expect(slow.interval <= .milliseconds(1600))
    #expect(slow.interval + learned.interval(for: .normal) * 2 < .seconds(5))
    learned.hurry()
    #expect(learned.interval(for: .normal) < tempo.interval(for: .normal))
    for _ in 0..<30 { learned.record(.seconds(1)) }
    #expect(learned.interval(for: .normal) == .milliseconds(800))
    #expect(learned.interval(for: .fast) == .milliseconds(220))
    #expect(learned.interval(for: .fast) > Rhythm.hurryControl + .milliseconds(80))
    for _ in 0..<1000 { learned.hurry() }
    #expect(learned.interval(for: .normal) == .milliseconds(800))
    for setting in [tempo, learned] {
      for speed in ComputerSpeed.allCases {
        let rush = TurnPace(
          speed: speed, rival: true, hurrying: true, playingOut: false, tempo: setting)
        let end = TurnPace(
          speed: speed, rival: true, hurrying: false, playingOut: true, tempo: setting)
        #expect(rush.interval == .milliseconds(145))
        #expect(end.interval == .milliseconds(100))
      }
    }
  }

  @Test(arguments: [-101, 101, Int.min, Int.max])
  func aCorruptMultiplierCannotAlterThinkingOrPresentationBudgets(_ value: Int) throws {
    let data = try JSONEncoder().encode(["pace": value])
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(PlayingTempo.self, from: data) }
  }
}
