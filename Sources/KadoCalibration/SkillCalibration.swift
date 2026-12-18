import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

enum SkillCalibration {
  static func run(rounds: Int, seed: UInt64, analyser: MoveAnalyser = .reference) async throws {
    guard rounds >= 2 else { throw CalibrationError.insufficientResults }
    let games = try await SkillGames.collect(rounds: rounds, seed: seed, analyser: analyser)
    let seats = Player.allCases.count
    let roundSize = ((Level.allCases.count + seats - 1) / seats) * seats * seats
    guard games.count == rounds * roundSize else { throw CalibrationError.insufficientResults }
    if let file = ProcessInfo.processInfo.environment["KADO_FIT_EXPORT"] {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      try encoder.encode(games).write(to: URL(filePath: file), options: .atomic)
    }
    for seat in Player.allCases {
      let observed = games.filter { $0.seat == seat }
      print(
        "seat", seat, "games", observed.count, "decisions",
        observed.reduce(0) { $0 + $1.analyses.count })
    }
    let samples = games.enumerated().compactMap { index, result -> PerformanceSample? in
      guard let game = GameQuality(result.analyses, for: result.seat) else { return nil }
      return PerformanceSample(level: result.level, game: game, fold: (index / roundSize) % 5)
    }
    let fit = try PerformanceFit.fit(samples)
    let errors = fit.validationErrors
    let rmse = sqrt(errors.reduce(0.0) { $0 + $1 * $1 } / Double(errors.count))
    print("out-of-fold seat observations", samples.count, "RMSE", rmse)
    let groups = Dictionary(grouping: samples.indices) { samples[$0].level }
    for level in groups.keys.sorted() {
      let residuals = groups[level]!.map { errors[$0] }
      print(
        "level", level.rawValue, "out-of-fold samples", residuals.count,
        String(format: "bias %+.1f SD %.1f", residuals.mean, residuals.standardDeviation))
    }
    print("disagreement weight", fit.uncertainty.disagreementWeight)
    for count in [4, 8, 12, 16, 20] {
      let deviation = fit.uncertainty.deviation(decisions: count, betweenCurveVariance: 0)
      print("decisions", count, "minimum Elo SD", deviation)
    }
    let path = URL.currentDirectory()
      .appending(path: "Sources/KadoMatchmaking/CalibratedPerformance.swift")
    try source(fit, analyser: analyser).write(to: path, atomically: true, encoding: .utf8)
    print("wrote", path.lastPathComponent)
  }

  static func source(_ fit: PerformanceFit, analyser: MoveAnalyser = .reference) -> String {
    func number(_ value: Double) -> String { String(format: "%.10f", value) }
    func vector(_ weights: GameQuality.Features, indent: String = "") -> String {
      let values = weights.indices.map { number(weights[$0]) }
      return """
        GameQuality.Features(
                \(indent)\(values.prefix(4).joined(separator: ", ")),
                \(indent)\(values.dropFirst(4).joined(separator: ", ")))
        """
    }
    func curve(_ model: PerformanceCurve, indent: String = "") -> String {
      let knots = model.knots.map {
        "\(indent)        .init(\(number($0.quality)), \(number($0.elo))),"
      }
      return """
        PerformanceCurve(
        \(indent)      weights: \(vector(model.weights, indent: indent)),
        \(indent)      knots: [
        \(knots.joined(separator: "\n"))
        \(indent)      ])
        """
    }
    func classifier(_ model: StyleClassifier, indent: String = "") -> String {
      """
      StyleClassifier(
      \(indent)      weights: \(vector(model.weights, indent: indent)),
      \(indent)      intercept: \(number(model.intercept)))
      """
    }
    let replySearch =
      fit.model.replySearch.map { branch in
        """
        ,
            replySearch: ReplySearch(
              classifier: \(classifier(branch.classifier, indent: "  ")),
              curve: \(curve(branch.curve, indent: "  ")))
        """
      } ?? ""
    let wideSearch =
      fit.model.wideSearch.map { branch in
        let depth = branch.depth.map { ",\n      depth: " + curve($0, indent: "  ") } ?? ""
        return """
          ,
              wideSearch: WideSearch(
                classifier: \(classifier(branch.classifier, indent: "  ")),
                support: \(classifier(branch.support, indent: "  ")),
                elo: \(number(branch.elo))\(depth))
          """
      } ?? ""
    return """
      extension GamePerformance {
        public static let analyserID = \(String(reflecting: analyser.identifier))
      }

      extension PerformanceModel {
        static let calibrated = PerformanceModel(
          development: \(curve(fit.model.development)),
          territory: \(curve(fit.model.territory)),
          style: \(classifier(fit.model.style))\(wideSearch)\(replySearch))
        static let uncertainty = PerformanceUncertainty(
          singleDecisionVariance: \(number(fit.uncertainty.singleDecisionVariance)),
          disagreementWeight: \(number(fit.uncertainty.disagreementWeight)))
      }

      """
  }
}
