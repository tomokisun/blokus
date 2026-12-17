import Foundation
import KadoAI
import KadoRules

package struct GameQuality: Sendable {
  package typealias Features = SIMD8<Double>

  package let features: Features
  package let decisionCount: Int

  package init?(_ analyses: [MoveAnalysis]) {
    var seen = Set<Int>()
    var development = PhaseQuality()
    var endgame = PhaseQuality()
    var searched = 0.0
    var matches = 0.0
    for decision in analyses.sorted(by: { $0.piecesPlaced < $1.piecesPlaced }) {
      guard decision.player == .blue, !decision.isForced, decision.legalMoveCount > 3,
        Piece.allCases.indices.contains(decision.piecesPlaced),
        (0...1).contains(decision.rankPercentile), decision.normalizedLoss.isFinite,
        decision.normalizedLoss >= 0, seen.insert(decision.piecesPlaced).inserted
      else { continue }
      if decision.phase == .endgame {
        endgame.record(decision)
      } else {
        development.record(decision)
        if let agreed = decision.matchesReplySearch {
          searched += 1
          if agreed { matches += 1 }
        }
      }
    }
    guard let available = development.average ?? endgame.average else { return nil }
    let early = development.average ?? available
    let late = endgame.average ?? available
    let agreement = matches / max(1, searched)
    decisionCount = seen.count
    features = Features(
      early.x, early.y, early.z, late.x, late.y, late.z, agreement, agreement * agreement)
  }

  private struct PhaseQuality {
    private var sum = SIMD3<Double>.zero
    private var weight = 0.0

    var average: SIMD3<Double>? { weight == 0 ? nil : sum / weight }

    mutating func record(_ decision: MoveAnalysis) {
      let count = Double(decision.legalMoveCount)
      let better = (1 - decision.rankPercentile) * (count - 1)
      let importance = min(1, (count / 50).squareRoot())
      let logRank = min(1, log(count / (better + 0.5)) / 5)
      let retainedValue = max(0, 1 - decision.normalizedLoss / 3)
      sum += importance * SIMD3(decision.rankPercentile, logRank, retainedValue)
      weight += importance
    }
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

  package let weights: GameQuality.Features
  package let knots: [Knot]

  package init(weights: GameQuality.Features, knots: [Knot]) {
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
