import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct ProxyRating: Sendable, Codable {
  let level: Level
  let style: ProxyStyle
  let elo: Double
  let standardError: Double

  struct Result: Sendable {
    let level: Level
    let opponents: [Double]
    let points: Double

    init(levels: Seats<Level>, scores: Scores, seat: Player) {
      level = levels[seat]
      let others = Player.allCases.filter { $0 != seat }
      opponents = others.map { Double(levels[$0].elo) }
      points = others.reduce(0.0) { $0 + scores.pairwisePoints(for: seat, against: $1) }
    }

    func residual(at elo: Double) -> Double {
      points - opponents.reduce(0.0) { $0 + Self.probability(elo, $1) }
    }

    static func probability(_ elo: Double, _ opponent: Double) -> Double {
      1 / (1 + pow(10, (opponent - elo) / 400))
    }
  }

  static func fit(style: ProxyStyle, results: [Result]) throws -> Self {
    guard let level = results.first?.level, results.allSatisfy({ $0.level == level }),
      results.contains(where: { $0.points > 0 }), results.contains(where: { $0.points < 3 })
    else { throw CalibrationError.insufficientResults }
    let slope = log(10.0) / 400
    let opponents = results.flatMap(\.opponents)
    let total = results.reduce(0.0) { $0 + $1.points }
    var rating = Double(level.elo)
    for _ in 0..<40 {
      var expected = 0.0
      var derivative = 0.0
      for rival in opponents {
        let p = Result.probability(rating, rival)
        expected += p
        derivative += slope * p * (1 - p)
      }
      let step = (total - expected) / derivative
      if abs(step) < 1e-7 {
        let variance = results.reduce(0.0) { sum, result in
          let residual = result.residual(at: rating)
          return sum + residual * residual
        }
        return Self(
          level: level, style: style, elo: rating, standardError: sqrt(variance) / derivative)
      }
      rating += min(200, max(-200, step))
    }
    throw CalibrationError.insufficientResults
  }

  static func measure(style: ProxyStyle, rounds: Int, seed: UInt64) async throws -> [Self] {
    if style == .ladder {
      return Level.allCases.map {
        Self(level: $0, style: style, elo: Double($0.elo), standardError: 0)
      }
    }
    let matches = SkillGames.schedule(rounds: rounds, seed: seed)
    let size = matches.count / rounds
    let results = try await SkillWorkers.map(Array(matches.indices)) { index in
      let match = matches[index]
      let seat = Player.allCases[(index / size) % Player.allCases.count]
      let game = try await match.skillGame(style: style, seat: seat, analysis: .disabled)
      return Result(levels: match.levels, scores: game.scores, seat: seat)
    }
    let groups = Dictionary(grouping: results, by: \.level)
    let ratings = try Level.allCases.map { try fit(style: style, results: groups[$0, default: []]) }
    print(
      style.rawValue, "reference games", matches.count,
      "mean game-clustered SE", ratings.map(\.standardError).mean)
    print("  reference Elo", ratings.map { Int($0.elo.rounded()) })
    return ratings
  }
}
