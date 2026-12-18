import KadoRules
import Testing

@testable import KadoAI
@testable import KadoMatchmaking

struct ChoiceProfileTests {
  private func decisions(alternative: Int, forecast: Double? = 0) throws -> [MoveAnalysis] {
    let move = try #require(Position().legalMoves().first)
    let values = (0..<64).map(Double.init)
    return (0..<12).map { turn in
      MoveAnalysis(
        player: .blue, move: move, piecesPlaced: turn, values: values,
        chosen: turn < 3 ? 63 : alternative, forecastPercentile: forecast)
    }
  }

  @Test func replyEvidenceRequiresRepeatedDistinctDecisionsAcrossBothEarlyPhases() throws {
    let move = try #require(Position().legalMoves().first)
    let values = (0..<64).map(Double.init)
    let sample = (0..<10).map { turn in
      MoveAnalysis(
        player: .blue, move: move, piecesPlaced: turn, values: values, chosen: 63,
        matchesReplySearch: turn < 8 ? turn >= 4 : nil,
        development: .init(values: values, chosen: turn < 8 ? 48 : 47))
    }
    let onlyOpening = try #require(GameQuality(Array(sample.prefix(4))))
    #expect(!onlyOpening.hasReplyEvidence)
    let repeated = Array(sample[3...5])
    #expect(GameQuality(repeated + repeated)?.hasReplyEvidence == false)
    let game = try #require(GameQuality(sample))
    #expect(game.hasReplyEvidence)
    #expect(game.replies[0] == 0.5)
    #expect(game.replies[2] == 1)
    #expect(game.replies[3] == 0)
    #expect(game.replies[4] == 1)
  }

  @Test func depthRequiresALateChoiceAndIgnoresMovesBeyondTheCandidateSet() throws {
    let move = try #require(Position().legalMoves().first)
    func sample(_ rank: Int) -> [MoveAnalysis] {
      (0..<16).map { turn in
        MoveAnalysis(
          player: .red, move: move, piecesPlaced: turn, values: (0..<64).map(Double.init),
          chosen: turn < 2 ? 63 : 63 - rank, forecastPercentile: 0)
      }
    }
    let complete = sample(20)
    let choices = try #require(GameQuality(complete, for: .red))
    #expect(choices.hasDepthEvidence)
    #expect(choices.depth == .one)
    #expect(GameQuality(sample(32), for: .red)?.depth == .zero)
    #expect(GameQuality(Array(complete.prefix(13)), for: .red)?.hasDepthEvidence == false)
    #expect(GameQuality(Array(complete.dropFirst(4)), for: .red)?.hasDepthEvidence == false)
    #expect(GameQuality(complete.reversed(), for: .red)?.depth == choices.depth)
  }

  @Test func incompleteGamesWithoutAnOpeningOrForecastStayOnTheReferenceCurves() throws {
    let game = try decisions(alternative: 58)
    #expect(GameQuality(Array(game.prefix(5)))?.choices == nil)
    #expect(GameQuality(Array(game.dropFirst(3)))?.choices == nil)
    #expect(GameQuality(try decisions(alternative: 58, forecast: nil))?.choices == nil)
  }

  @Test func briefRecordsStillUseOnlyTheTwoGeneralCurves() throws {
    let incomplete = try #require(GameQuality(Array(try decisions(alternative: 60).prefix(3))))
    let model = PerformanceModel.calibrated
    let general = PerformanceModel(
      development: model.development, territory: model.territory, style: model.style)
    #expect(model.estimate(for: incomplete) == general.estimate(for: incomplete))
  }

  @Test func ambiguityIncludesDisagreementWithinEachSearchStyle() {
    var estimate = PerformanceEstimate(1000)
    estimate.blend(.init(1200), weight: 0.25)
    #expect(estimate.rating == 1050)
    #expect(estimate.betweenCurveVariance == 7500)
    estimate.blend(.init(1050), weight: 0.5)
    #expect(estimate.rating == 1050)
    #expect(estimate.betweenCurveVariance == 3750)
    estimate.blend(.init(2400), weight: 0)
    #expect(estimate.betweenCurveVariance == 3750)
    estimate.blend(.init(1800), weight: 1)
    #expect(estimate == PerformanceEstimate(1800))
  }

  @Test func aBestImmediateOrForecastChoiceContributesNoJointLoss() throws {
    let best = try #require(GameQuality(try decisions(alternative: 63))?.choices)
    let preferred = try #require(GameQuality(try decisions(alternative: 43, forecast: 1))?.choices)
    for i in 4...5 {
      #expect(best[i] == 0)
      #expect(preferred[i] == 0)
    }
    #expect(preferred[6] > 0)
  }

  @Test func bothPrecisionAndAlternativesMustSupportTheUpperEstimate() {
    let strong = StyleClassifier(weights: .zero, intercept: 20)
    let weak = StyleClassifier(weights: .zero, intercept: -20)
    #expect(strong.weight(.zero, supportedBy: strong) > 0.99)
    #expect(strong.weight(.zero, supportedBy: weak) < 0.01)
    #expect(weak.weight(.zero, supportedBy: strong) < 0.01)
  }

  @Test func onlyCompetitiveAlternativesContributeToWiderSearchEvidence() throws {
    let inside = try decisions(alternative: 32)
    let outside = try decisions(alternative: 31)
    let signatures = try #require(GameQuality(inside)?.choices)
    let unlikely = try #require(GameQuality(outside)?.choices)
    #expect(signatures[3] == 1)
    #expect(signatures[4] > 0 && signatures[4] < 1)
    #expect(signatures[5] > 0 && signatures[5] < 1)
    #expect(abs(signatures[6] * signatures[6] - signatures[4]) < 1e-12)
    #expect(abs(signatures[7] * signatures[7] - signatures[5]) < 1e-12)
    for i in 3..<8 { #expect(unlikely[i] == 0) }
    #expect(GameQuality(inside + inside)?.choices == signatures)
    #expect(GameQuality(inside.reversed())?.choices == signatures)
  }
}
