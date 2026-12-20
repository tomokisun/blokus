import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import KadoCalibration

struct FitTests {
  @Test func tenToOneOddsSpanFourHundredEloAndTheFirstLevelIsFixed() throws {
    let wins = Array(repeating: [Comparison(first: 1, second: 0, result: 1)], count: 10)
    let fit = try BradleyTerry.fit(wins + [[Comparison(first: 0, second: 1, result: 1)]], count: 2)
    #expect(fit.rounded == [800, 1200])
    #expect(fit.gapErrors[0] > 0)
  }

  @Test func mixedOrderComparisonsAndTiesRecoverTheSameRatingDifferences() throws {
    let games = [
      [Comparison(first: 0, second: 1, result: 0.5)],
      [Comparison(first: 2, second: 1, result: 1)],
      [Comparison(first: 1, second: 2, result: 0)],
      [Comparison(first: 2, second: 1, result: 1)],
      [Comparison(first: 1, second: 2, result: 1)],
    ]
    let fit = try BradleyTerry.fit(games, count: 3)
    #expect(fit.rounded == [800, 800, 991])
  }

  @Test func anchorResultsStayFixedAndOnlyNewRatingsAccumulateUncertainty() throws {
    let games = [
      [Comparison(first: 0, second: 1, result: 1)],
      [Comparison(first: 2, second: 1, result: 1)],
      [Comparison(first: 1, second: 2, result: 0)],
      [Comparison(first: 2, second: 1, result: 0)],
    ]
    let fit = try BradleyTerry.fit(games, count: 3, anchors: [800, 1991])
    #expect(fit.rounded == [800, 1991, 2111])
    #expect(fit.gapErrors[0] == 0)
    #expect(fit.gapErrors[1] > 0)
  }

  @Test func everyNewStepNeedsAtLeastFortyEloAndAConfidentPositiveGap() {
    let small = RatingFit(ratings: [800, 1991, 2030], gapErrors: [0, 1])
    let uncertain = RatingFit(ratings: [800, 1991, 2051], gapErrors: [0, 31])
    let clear = RatingFit(ratings: [800, 1991, 2031, 2095], gapErrors: [0, 20, 11])
    #expect(small.supportsExtension(after: 2) == false)
    #expect(uncertain.supportsExtension(after: 2) == false)
    #expect(clear.supportsExtension(after: 2))
  }

  @Test func aLongThinkRatingNeedsFiftyEloAndALowerLimitOfTwentyFiveWithoutRounding() {
    let original = Level.allCases.prefix(26).map { Double($0.elo) }
    func passes(_ gap: Double, _ standardError: Double) -> Bool {
      let fit = RatingFit(
        ratings: original + [2357 + gap],
        gapErrors: Array(repeating: 0, count: 25) + [standardError])
      return fit.supportsExtension(after: 26)
    }
    #expect(!passes(49.9, 1))
    #expect(!passes(50, 13))
    #expect(passes(50, 12))
  }

  @Test func aSpatialStepMustClearTheLowerConfidenceLimitStrictly() {
    func passes(after fixed: Int, gap: Double, error: Double) -> Bool {
      let anchors = Level.allCases.prefix(fixed).map { Double($0.elo) }
      let fit = RatingFit(
        ratings: anchors + [anchors.last! + gap],
        gapErrors: Array(repeating: 0, count: fixed - 1) + [error])
      return fit.supportsExtension(after: fixed)
    }
    #expect(passes(after: 27, gap: 74, error: 25))
    #expect(!passes(after: 28, gap: 74, error: 25))
    #expect(passes(after: 28, gap: 74, error: 24.99))
    #expect(passes(after: 28, gap: 50, error: 12))
    #expect(!passes(after: 28, gap: 49.99, error: 12))
  }

  @Test func disconnectedLevelsCannotYieldAConfidentFit() {
    let games = [[Comparison(first: 0, second: 2, result: 0.5)]]
    #expect(throws: CalibrationError.insufficientResults) {
      try BradleyTerry.fit(games, count: 3)
    }
  }

  @Test func theNewFitKeepsThePublishedTwentyNineRatingsFixed() {
    #expect(SelfPlay.anchors.map(\.rawValue) == Array(1...29))
    #expect(SelfPlay.anchors.last?.elo == 2564)
  }

  @Test func everyNewLevelMeetsItsPredecessorAndTheAnchorInEverySeat() {
    let games = SelfPlay.schedule(rounds: 1, seed: 42)
    let additions = Level.allCases.dropFirst(SelfPlay.anchors.count)
    #expect(games.count == additions.count * 4)
    for level in additions {
      for player in Player.allCases {
        #expect(
          games.contains { game in
            let seats = Player.allCases.map { game.levels[$0].rawValue }
            return game.levels[player] == level && seats.contains(level.rawValue - 1)
              && seats.contains(SelfPlay.anchors.last!.rawValue)
          })
      }
    }
  }

  @Test func theChallengeRotatesOneTopSeatAgainstThreeCopiesOfTheFixedAnchor() {
    let matches = SelfPlay.challenge(rounds: 3, seed: 33)
    #expect(matches.count == 12)
    for player in Player.allCases {
      #expect(matches.count { $0.levels[player] == .strongest } == 3)
      #expect(matches.count { $0.levels[player] == SelfPlay.anchors.last } == 9)
    }
  }

  @Test func everyQuartetVisitsEverySeatExactlyOnce() {
    let games = SelfPlay.schedule(rounds: 1, seed: 42)
    for first in stride(from: 0, to: games.count, by: 4) {
      let quartet = games[first..<(first + 4)]
      let reference = quartet.map { $0.levels.blue }.sorted()
      for player in Player.allCases {
        let levels = quartet.map { $0.levels[player] }.sorted()
        if levels != reference {
          Issue.record("A quartet was not rotated through each seat")
          return
        }
      }
    }
    #expect(games.count.isMultiple(of: 4))
  }
}
