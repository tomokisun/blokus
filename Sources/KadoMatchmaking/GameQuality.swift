import Foundation
import KadoAI
import KadoRules

package struct GameQuality: Sendable {
  package let features: SIMD4<Double>
  package let decisionCount: Int

  package init?(_ analyses: [MoveAnalysis]) {
    var seen = Set<Int>()
    var percentile = 0.0
    var logRank = 0.0
    var retainedValue = 0.0
    var weight = 0.0
    var searched = 0.0
    var matches = 0.0
    for decision in analyses.sorted(by: { $0.piecesPlaced < $1.piecesPlaced }) {
      guard decision.player == .blue, !decision.isForced, decision.legalMoveCount > 3,
        Piece.allCases.indices.contains(decision.piecesPlaced),
        (0...1).contains(decision.rankPercentile), decision.normalizedLoss.isFinite,
        decision.normalizedLoss >= 0, seen.insert(decision.piecesPlaced).inserted
      else { continue }
      let count = Double(decision.legalMoveCount)
      let better = (1 - decision.rankPercentile) * (count - 1)
      let phaseWeight = decision.phase == .endgame ? 0.8 : 1
      let importance = phaseWeight * min(1, (count / 50).squareRoot())
      weight += importance
      percentile += importance * decision.rankPercentile
      logRank += importance * min(1, log(count / (better + 0.5)) / 5)
      retainedValue += importance * max(0, 1 - decision.normalizedLoss / 3)
      if let agreed = decision.matchesReplySearch {
        searched += 1
        if agreed { matches += 1 }
      }
    }
    guard weight > 0 else { return nil }
    decisionCount = seen.count
    features = SIMD4(
      percentile / weight, logRank / weight, retainedValue / weight, matches / max(1, searched))
  }
}

package struct PerformanceCurve: Sendable {
  package struct Knot: Sendable {
    package let quality: Double
    package let elo: Double

    package init(_ quality: Double, _ elo: Double) {
      self.quality = quality
      self.elo = elo
    }
  }

  package let weights: SIMD4<Double>
  package let knots: [Knot]

  package init(weights: SIMD4<Double>, knots: [Knot]) {
    self.weights = weights
    self.knots = knots
  }

  package func rating(for game: GameQuality) -> Double {
    rating(at: (weights * game.features).sum())
  }

  package func rating(at quality: Double) -> Double {
    guard let index = knots.firstIndex(where: { $0.quality >= quality }) else {
      return knots.last!.elo
    }
    guard index > 0 else { return knots[0].elo }
    let lower = knots[index - 1]
    let upper = knots[index]
    let fraction = (quality - lower.quality) / (upper.quality - lower.quality)
    return lower.elo + fraction * (upper.elo - lower.elo)
  }
}
