import Foundation
import KadoRules

struct RatingEvidence {
  let residual: Double
  let information: Double

  init(at rating: Double, against table: ComputerTable, points: (Player) -> Double) {
    var difference = 0.0
    var curvature = 0.0
    for opponent in Player.allCases where opponent != .blue {
      let gap = Double(table[opponent]!.elo) - rating
      let expectation = 1 / (1 + pow(10, gap / 400))
      difference += points(opponent) - expectation
      curvature += expectation * (1 - expectation)
    }
    residual = difference / 3
    information = curvature / 3
  }

  func measuredChange(
    at rating: Double, placement: Place, isLast: Bool, performance: GamePerformance?
  ) -> Double {
    let result = 32 * residual
    if placement == .first && result < 0 || isLast && result > 0 { return 0 }
    guard let performance else { return result }
    let confidence = min(1, Double(performance.decisionCount) / 12)
    let adjustment = (performance.rating - rating) * 0.025 * confidence
    let limit = min(4, abs(result) / 2)
    return result + max(-limit, min(limit, adjustment))
  }
}

struct SkillMeasurement: Equatable, Codable, Sendable {
  private static let mismatchVariance = 40.0 * 40
  private static let eloSlope = log(10.0) / 400
  private(set) var variance = 650.0 * 650

  mutating func estimate(
    from rating: Double, performance: GamePerformance?, against table: ComputerTable,
    points: (Player) -> Double
  ) -> Double {
    var estimate = rating
    if let performance {
      let noise = performance.uncertainty * performance.uncertainty + Self.mismatchVariance
      let gain = variance / (variance + noise)
      estimate += gain * (performance.rating - rating)
      variance = gain * noise
    }
    let results = RatingEvidence(at: estimate, against: table, points: points)
    let slope = Self.eloSlope
    variance = 1 / (1 / variance + slope * slope * results.information)
    return estimate + variance * slope * results.residual
  }
}
