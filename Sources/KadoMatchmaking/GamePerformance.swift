import KadoAI
import KadoRules

public struct GamePerformance: Equatable, Sendable {
  public let rating: Double
  public let uncertainty: Double
  public let decisionCount: Int

  public init?(analyses: [MoveAnalysis], for human: Player = .blue) {
    guard let game = GameQuality(analyses.filter { $0.analyserID == Self.analyserID }, for: human)
    else {
      return nil
    }
    decisionCount = game.decisionCount
    rating = PerformanceModel.calibrated.estimate(for: game).rating
    uncertainty = (PerformanceModel.singleDecisionVariance / Double(decisionCount)).squareRoot()
  }
}
