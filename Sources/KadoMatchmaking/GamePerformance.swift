import KadoAI

public struct GamePerformance: Equatable, Sendable {
  public let rating: Double
  public let uncertainty: Double
  public let decisionCount: Int

  public init?(analyses: [MoveAnalysis]) {
    guard let game = GameQuality(analyses) else { return nil }
    decisionCount = game.decisionCount
    rating = PerformanceCurve.calibrated.rating(for: game)
    uncertainty = (PerformanceCurve.singleDecisionVariance / Double(decisionCount)).squareRoot()
  }
}
