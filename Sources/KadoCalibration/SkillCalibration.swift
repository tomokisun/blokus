import Foundation
import KadoMatchmaking

enum SkillCalibration {
  static func run(rounds: Int, seed: UInt64) async throws {
    guard rounds >= 2 else { throw CalibrationError.insufficientResults }
    let games = try await SkillGames.collect(rounds: rounds, seed: seed)
    let roundSize = games.count / rounds
    let samples = games.enumerated().compactMap { index, result -> PerformanceSample? in
      guard let game = GameQuality(result.game.analyses) else { return nil }
      return PerformanceSample(level: result.level, game: game, fold: (index / roundSize) % 5)
    }
    let fit = try PerformanceFit.fit(samples)
    let errors = fit.validationErrors
    let rmse = sqrt(errors.reduce(0.0) { $0 + $1 * $1 } / Double(errors.count))
    print("out-of-fold games", samples.count, "RMSE", rmse)
    let groups = Dictionary(grouping: samples.indices) { samples[$0].level }
    for level in groups.keys.sorted() {
      let residuals = groups[level]!.map { errors[$0] }
      print(
        "level", level.rawValue, "out-of-fold games", residuals.count,
        String(format: "bias %+.1f SD %.1f", residuals.mean, residuals.standardDeviation))
    }
    for count in [4, 8, 12, 16, 20] {
      print("decisions", count, "Elo SD", sqrt(fit.singleDecisionVariance / Double(count)))
    }
    let path = URL.currentDirectory()
      .appending(path: "Sources/KadoMatchmaking/CalibratedPerformance.swift")
    try source(fit).write(to: path, atomically: true, encoding: .utf8)
    print("wrote", path.lastPathComponent)
  }

  static func source(_ fit: PerformanceFit) -> String {
    func number(_ value: Double) -> String { String(format: "%.10f", value) }
    let weights = fit.curve.weights.indices.map { number(fit.curve.weights[$0]) }
    let knots = fit.curve.knots.map {
      "      .init(\(number($0.quality)), \(number($0.elo))),"
    }
    return """
      extension PerformanceCurve {
        static let calibrated = PerformanceCurve(
          weights: GameQuality.Features(
            \(weights.prefix(4).joined(separator: ", ")),
            \(weights.dropFirst(4).joined(separator: ", "))),
          knots: [
      \(knots.joined(separator: "\n"))
          ])
        static let singleDecisionVariance = \(number(fit.singleDecisionVariance))
      }

      """
  }
}
