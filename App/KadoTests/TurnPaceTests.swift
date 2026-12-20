import KadoMatchmaking
import KadoRules
import Synchronization
import Testing

@testable import Kado

@MainActor
struct TurnPaceTests {
  @Test func theWholeRoundIncludesTheWinningPreviewAndTheRivalStillFitsInFiveSeconds() {
    func turn(_ speed: ComputerSpeed, rival: Bool = false, rushed: Bool = false) -> TurnPace {
      TurnPace(speed: speed, rival: rival, hurrying: rushed, playingOut: false)
    }
    let normal = turn(.normal)
    let rival = turn(.normal, rival: true)
    #expect(normal.interval >= .milliseconds(800))
    #expect(rival.interval <= .milliseconds(1600))
    #expect(normal.interval * 2 + rival.interval < .seconds(5))
    #expect(turn(.fast).interval < normal.interval)
    #expect(turn(.normal, rushed: true).interval < turn(.fast).interval)
    for pace in [normal, rival, turn(.fast), turn(.fast, rushed: true)] {
      for spent in [Duration.zero, .milliseconds(122), .milliseconds(868), .seconds(2)] {
        let elapsed = spent + pace.readingTime(after: spent)
        #expect(
          elapsed + pace.decisionTime(after: elapsed) == max(spent + pace.resolution, pace.interval)
        )
      }
      #expect(pace.decisionTime(after: .seconds(10)) == .zero)
    }
  }

  @Test func theHandOffShowsTheSeatThenTheLeaderAndHurryControlBeforeAFastDecision() {
    let fast = TurnPace(speed: .fast, rival: false, hurrying: false, playingOut: false)
    #expect(.zero < Rhythm.seatChange)
    #expect(Rhythm.seatChange < Rhythm.firstCandidates)
    #expect(Rhythm.firstCandidates < Rhythm.hurryControl)
    #expect(Rhythm.hurryControl < fast.readingTime(after: .zero))
  }

  @Test func anExtendedSearchStillShowsTheWinnerAndLeavesTimeForDelivery() {
    for rushing in [false, true] {
      let pace = TurnPace(speed: .normal, rival: true, hurrying: rushing, playingOut: false)
      #expect(pace.readingTime(after: .seconds(2)) == .zero)
      #expect(pace.decisionTime(after: .seconds(2)) >= .milliseconds(55))
      #expect(pace.decisionTime(after: .milliseconds(9_880)) == .milliseconds(20))
      #expect(pace.decisionTime(after: .milliseconds(9_900)) == .zero)
    }
  }

  @Test func theFirstComputerLetsTheFourCornersLightEvenWhenThePlayerHurries() {
    for speed in [ComputerSpeed.normal, .fast] {
      let pace = TurnPace(
        speed: speed, rival: false, hurrying: true, playingOut: false, opening: true)
      #expect(pace.readingTime(after: .zero) > .milliseconds(Rhythm.openingCorner(3)))
      #expect(pace.interval == Rhythm.openingDelay)
    }
  }

  @Test func hurryingWhileASearchIsPendingNeverChangesItsSeedOrStartsASecondSearch() async throws {
    let table = PlayerProfile().nextTable.assigning(Seating(human: .yellow))
    let archive = Archive(match: Match(table: table, seed: 801))
    let begin = AsyncStream<Void>.makeStream()
    let end = AsyncStream<Void>.makeStream()
    let calls = Mutex([UInt64]())
    let model = GameModel(store: .temporary, archive: archive) { position, _, seed in
      calls.withLock { $0.append(seed) }
      begin.continuation.yield(())
      for await _ in end.stream { break }
      try Task.checkCancellation()
      return position.legalMoves().last
    }
    model.play()
    var iterator = begin.stream.makeAsyncIterator()
    await iterator.next()
    model.hurry()
    model.hurry()
    #expect(model.hurrying)
    #expect(model.match?.history.isEmpty == true)
    end.continuation.finish()
    await model.waitForTurns()
    #expect(!model.hurrying)
    #expect(calls.withLock { $0 } == [801])
    let expected = try #require(Position().legalMoves().last)
    #expect(model.match?.game.record.moves == [expected])
    #expect(model.chosenReply == nil)
    #expect(model.humanTurn)
    model.hurry()
    #expect(!model.hurrying)
  }
}

extension TurnPaceTests {
  @Test(arguments: [1, 2])
  func theLeaderDevelopsThroughoutAnExtendedSearchAndLandsWithoutAnotherPause(seconds: Int) {
    let duration = Duration.seconds(seconds)
    let delay = Rhythm.ringDelay(extended: true)
    #expect(delay < duration / 4)
    #expect(delay < Rhythm.ringDelay(extended: false))
    let steps = (0...(seconds * 10)).map {
      CandidateDisplay.leaderOpacity(progress: Double($0) / Double(seconds * 10))
    }
    #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 })
    #expect(steps.allSatisfy { (0.5...0.7).contains($0) })
    for speed in [ComputerSpeed.normal, .fast] {
      let pace = TurnPace(speed: speed, rival: true, hurrying: false, playingOut: false)
      #expect(pace.readingTime(after: duration) == .zero)
      #expect(pace.decisionTime(after: duration) <= Motion.touch.duration)
    }
  }
}
