import KadoMatchmaking
import KadoRules
import Testing

@testable import KadoAI
@testable import KadoCalibration

struct PerformanceFitTests {
  @Test func theFitPoolsReversalsAndMeasuresErrorsOutsideEachTrainingFold() throws {
    let samples = try trainingGames()
    let result = try PerformanceFit.fit(samples)
    let base = result.model.development
    let extensionCurve = result.model.territory
    #expect(base.knots.count - 1 < SelfPlay.anchors.count)
    #expect(base.knots.last?.elo == extensionCurve.knots.first?.elo)
    let upper = try #require(extensionCurve.knots.last)
    #expect(upper.elo > Double(Level.strongest.elo))
    for curve in [base, extensionCurve] {
      let knots = curve.knots
      #expect(
        zip(knots, knots.dropFirst()).allSatisfy { $0.quality < $1.quality && $0.elo < $1.elo })
      #expect(curve.weights.indices.allSatisfy { curve.weights[$0] >= 0 })
    }
    let style = result.model.style
    #expect(style.weights.indices.allSatisfy { style.weights[$0] >= 0 })
    #expect(result.validationErrors.count == samples.count)
    #expect(result.uncertainty.singleDecisionVariance > 0)
    #expect(result.uncertainty.disagreementWeight >= 0)
    let firstSource = SkillCalibration.source(result)
    #expect(firstSource.contains("disagreementWeight:"))
    #expect(try SkillCalibration.source(PerformanceFit.fit(samples)) == firstSource)
    let otherSource = SkillCalibration.source(result, analyser: .territory)
    #expect(otherSource.contains(MoveAnalyser.territory.identifier))
    #expect(otherSource != firstSource)
  }

  @Test func extendingTheFixedRatingsDoesNotMoveTheTerritoryBoundary() throws {
    let samples = try trainingGames()
    let territoryLevels = Set(samples.filter(\.usesTerritory).map(\.level.rawValue))
    #expect(territoryLevels == Set(21...Level.strongest.rawValue))
    #expect(SelfPlay.anchors.last?.rawValue == 29)
    #expect(SelfPlay.anchors.count == 29)
    let fit = try PerformanceFit.fit(samples)
    #expect(fit.model.wideSearch == nil)
    #expect(fit.model.replySearch == nil)
    #expect(fit.model.development.knots.last?.elo == 2020)
  }

  @Test func theAdditionalStyleRequiresForecastsAndUsesOnlyTrainingFolds() throws {
    let samples = try trainingGames(forecasts: true)
    let fit = try PerformanceFit.fit(samples)
    let branch = try #require(fit.model.wideSearch)
    #expect(branch.classifier.weights.indices.allSatisfy { branch.classifier.weights[$0] >= 0 })
    #expect(branch.support.weights.indices.allSatisfy { branch.support.weights[$0] >= 0 })
    #expect(branch.elo.isFinite)
    #expect(fit.validationErrors.count == samples.count)
    #expect(fit.validationErrors.allSatisfy { $0.isFinite })
    #expect(SkillCalibration.source(fit).contains("wideSearch: WideSearch("))
  }

  @Test func sustainedReplyChoicesRefineTheUpperDevelopmentRange() throws {
    let samples = try trainingGames(forecasts: true, replies: true)
    let fit = try PerformanceFit.fit(samples)
    let reply = try #require(fit.model.replySearch)
    let levels = Set(samples.filter(\.searchesReplies).map(\.level.rawValue))
    #expect(levels == Set(17...20))
    #expect(reply.curve.knots.first?.elo == 1713.5)
    #expect(reply.curve.knots.last?.elo == fit.model.territory.knots.first?.elo)
    #expect(SkillCalibration.source(fit).contains("replySearch: ReplySearch("))
  }

  @Test func balancingTheBlendedPredictionPreservesTheBoundaryAndRecoversTheDeepMean() throws {
    let samples = try trainingGames(forecasts: true)
    let lower = try #require(samples.first { $0.level.rawValue == 23 })
    let higher = try #require(samples.first { $0.level.rawValue == 25 })
    let prior = StyleClassifier(weights: .zero, intercept: 0)
    let reference = PerformanceCurve(
      weights: .zero, knots: [.init(-1, 2020), .init(0, 2180)])
    let wide = PerformanceModel.WideSearch(
      classifier: prior, support: prior, elo: 2508,
      depth: PerformanceCurve(weights: .zero, knots: [.init(0, 2508)]))
    let fit = SearchCalibration(territory: reference, wideSearch: wide)
      .balanced(on: [lower, higher])
    let calibrated = try #require(fit.wideSearch)
    #expect(fit.territory.knots.first?.elo == 2020)
    #expect(fit.territory.rating(for: lower.game.territory) < 2180)
    #expect(calibrated.classifier.intercept == calibrated.support.intercept)
    let choices = try #require(higher.game.choices)
    let weight = calibrated.classifier.weight(choices, supportedBy: calibrated.support)
    let base = fit.territory.rating(for: higher.game.territory)
    let combined = base + weight * (calibrated.rating(for: higher.game) - base)
    #expect(abs(combined - higher.elo) < 0.00001)
  }

  @Test func trainingWithoutIndependentValidationOrLadderCoverageIsRejected() throws {
    let samples = try trainingGames()
    #expect(throws: CalibrationError.insufficientResults) {
      try PerformanceFit.fit(samples.filter { $0.fold == 0 })
    }
    #expect(throws: CalibrationError.insufficientResults) {
      try PerformanceFit.fit(samples.filter { $0.level != .strongest })
    }
  }

  private func trainingGames(forecasts: Bool = false, replies: Bool = false) throws
    -> [PerformanceSample]
  {
    let move = try #require(Position().legalMoves().first)
    let values = (0...(Level.allCases.count * 2)).map(Double.init)
    var samples = [PerformanceSample]()
    for fold in 0..<3 {
      for (index, level) in Level.allCases.enumerated() {
        let inverted = index == 1 ? 2 : index == 2 ? 1 : index
        let analyses = (0..<(forecasts ? 12 : 1)).map { turn in
          MoveAnalysis(
            player: .blue, move: move, piecesPlaced: turn, values: values,
            chosen: inverted * 2 + fold,
            matchesReplySearch: replies && turn < 8 ? turn < index - 14 + fold : nil,
            development: replies ? .init(values: values, chosen: inverted * 2 + fold) : nil,
            forecastPercentile: forecasts ? Double(index + 1) / Double(Level.allCases.count) : nil)
        }
        let game = try #require(GameQuality(analyses))
        samples.append(PerformanceSample(level: level, game: game, fold: fold))
      }
    }
    return samples
  }
}
