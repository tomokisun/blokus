import KadoMatchmaking
import KadoRules
import Testing

@testable import KadoAI
@testable import KadoCalibration

struct PerformanceFitTests {
  @Test func theFitPoolsReversalsAndMeasuresErrorsOutsideEachTrainingFold() throws {
    let samples = try trainingGames()
    let result = try PerformanceFit.fit(samples)
    let knots = result.curve.knots
    let ladder = knots.filter { $0.elo <= Double(Level.strongest.elo) }
    #expect(ladder.count < Level.allCases.count)
    let upper = try #require(knots.last)
    #expect(upper.elo > Double(Level.strongest.elo))
    #expect(zip(knots, knots.dropFirst()).allSatisfy { $0.quality < $1.quality && $0.elo < $1.elo })
    #expect(result.curve.weights.indices.allSatisfy { result.curve.weights[$0] >= 0 })
    #expect(result.validationErrors.count == samples.count)
    #expect(result.singleDecisionVariance > 0)
    let firstSource = SkillCalibration.source(result)
    #expect(try SkillCalibration.source(PerformanceFit.fit(samples)) == firstSource)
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

  private func trainingGames() throws -> [PerformanceSample] {
    let move = try #require(Position().legalMoves().first)
    let values = (0...(Level.allCases.count * 2)).map(Double.init)
    var samples = [PerformanceSample]()
    for fold in 0..<3 {
      for (index, level) in Level.allCases.enumerated() {
        let inverted = index == 1 ? 2 : index == 2 ? 1 : index
        let decision = MoveAnalysis(
          player: .blue, move: move, piecesPlaced: 0, values: values, chosen: inverted * 2 + fold)
        let game = try #require(GameQuality([decision]))
        samples.append(PerformanceSample(level: level, game: game, fold: fold))
      }
    }
    return samples
  }
}
