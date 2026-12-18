import KadoRules
import Testing

@testable import Kado

struct ResultSequenceTests {
  @Test(arguments: [-34, -3, -1, 0, 1, 4, 28])
  func eachPlaceAppearsOnceFromLastToFirstBeforeTheExactRatingChange(_ delta: Int) {
    let standings: [Player] = [.green, .red, .blue, .yellow]
    let beats = ResultSequence(standings: standings, won: true, change: delta).beats
    #expect(beats.first?.moment == .reveal(.yellow))
    #expect(beats.last?.cue == .win)
    #expect(beats.map(\.time) == beats.map(\.time).sorted())
    let order = beats.compactMap { step -> Player? in
      if case .reveal(let player) = step.moment { return player }
      return nil
    }
    #expect(order == Array(standings.reversed()))
    let changes = beats.compactMap { step -> Int? in
      if case .rating(let value) = step.moment { return value }
      return nil
    }
    #expect(changes.count == min(abs(delta), 6))
    #expect(changes.last ?? 0 == delta)
    #expect(Set(changes).count == changes.count)
    #expect(beats.count { $0.cue == .score } == 4)
  }

  @Test func theFinalScoreSettlesBeforeTheRatingRollAndTheRollFinishesBeforeTheCrescendo() throws {
    let beats = ResultSequence(standings: Player.allCases, won: true, change: 18).beats
    let count = try #require(beats.last { $0.cue == .score })
    let first = try #require(beats.first { $0.cue == .rating })
    let last = try #require(beats.last { $0.cue == .rating })
    let finish = try #require(beats.last)
    #expect(first.time >= count.time + Int(Motion.touch.seconds * 1000))
    #expect(
      last.time - first.time + Int(Motion.touch.seconds * 1000) == Int(Motion.roll.seconds * 1000))
    #expect(finish.time > last.time + Int(Motion.touch.seconds * 1000))
    #expect(finish.time < 2_000)
  }

  @Test(arguments: [-23, -1, 0, 1, 18])
  func rollingThroughADigitBoundaryAlwaysShowsTheSameChangeAsTheTotal(_ change: Int) {
    let previous = change < 0 ? 1_002 : 997
    let frames = (0...120).map { step in
      RatingFrame(previous: previous, change: change, amount: Double(change) * Double(step) / 100)
    }
    #expect(frames.first?.rating == previous)
    #expect(frames.last?.rating == previous + change)
    #expect(frames.allSatisfy { $0.rating - previous == $0.delta })
    #expect(
      zip(frames, frames.dropFirst()).allSatisfy { a, b in
        change < 0 ? a.rating >= b.rating : a.rating <= b.rating
      })
  }

  @Test func measuringAndResignationNeverRevealAnUnpublishedRatingOrImaginaryScores() {
    let steps = ResultSequence(standings: [], won: false, change: nil).beats
    #expect(steps.map(\.cue) == [.finish])
    let measuring = ResultSequence(standings: Player.allCases, won: false, change: nil)
    #expect(!measuring.beats.contains { $0.cue == .rating })
    #expect(measuring.beats.last?.cue == .finish)
  }
}
