import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct SkillGame: Sendable {
  let scores: Scores
  let analyses: [MoveAnalysis]
  let milliseconds: [Double]
}

extension Match {
  func analyzedGame() async throws -> SkillGame {
    var random = RandomStream(seed: seed)
    var position = Position()
    var analyses = [MoveAnalysis]()
    var times = [Double]()
    while let player = position.turn {
      let opponent = Opponent(level: levels[player])
      guard let move = try await opponent.chooseMove(in: position, seed: random.next()) else {
        throw CalibrationError.missingMove
      }
      if player == .blue {
        let start = ContinuousClock.now
        analyses.append(try await MoveAnalysis.analyze(move, in: position))
        times.append(start.duration(to: .now).milliseconds)
      }
      try position.play(move)
    }
    return SkillGame(scores: position.finalScores!, analyses: analyses, milliseconds: times)
  }
}

enum SkillGames {
  static func schedule(rounds: Int, seed: UInt64) -> [Match] {
    var stream = RandomStream(seed: seed)
    var matches = [Match]()
    for round in 0..<rounds {
      var levels = Level.allCases
      while !levels.count.isMultiple(of: 4) {
        levels.append(Level.allCases[stream.index(below: Level.allCases.count)])
      }
      if round.isMultiple(of: 3) {
        levels.shuffle(using: &stream)
      } else {
        let shift = stream.index(below: 4)
        levels = Array(levels.dropFirst(shift)) + levels.prefix(shift)
      }
      for start in stride(from: 0, to: levels.count, by: 4) {
        var group = Array(levels[start..<(start + 4)])
        group.shuffle(using: &stream)
        for _ in 0..<4 {
          let seats = Seats(blue: group[0], yellow: group[1], red: group[2], green: group[3])
          matches.append(Match(levels: seats, seed: stream.next()))
          group.append(group.removeFirst())
        }
      }
    }
    return matches
  }

  static func collect(rounds: Int, seed: UInt64, workers: Int = SkillWorkers.limit)
    async throws -> [(level: Level, game: SkillGame)]
  {
    let matches = schedule(rounds: rounds, seed: seed)
    let games = try await SkillWorkers.map(matches, workers: workers) {
      try await $0.analyzedGame()
    }
    let times = games.flatMap(\.milliseconds).sorted()
    print("games", games.count, "workers", workers)
    print(
      "analysis decisions", times.count, "p50/p95/p99/max ms",
      [
        times[times.count / 2], times[times.count * 95 / 100],
        times[times.count * 99 / 100], times.last!,
      ].map { String(format: "%.4f", $0) })
    return zip(matches, games).map { ($0.levels.blue, $1) }
  }
}
