import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct SkillGame: Sendable {
  enum Analysis: Sendable {
    case disabled, offline, training, interactive, live

    func evaluate(_ move: Move, in position: Position, using analyser: MoveAnalyser) async throws
      -> MoveAnalysis?
    {
      switch self {
      case .disabled, .live:
        return nil
      case .offline, .training:
        return try await analyser.analyze(move, in: position, until: nil)
      case .interactive:
        do {
          return try await analyser.analyze(move, in: position)
        } catch MoveAnalysis.AnalysisError.deadlineExceeded {
          return nil
        }
      }
    }
  }

  struct DeadlineReport: Sendable, Codable {
    let decisions: Int
    let timeouts: Int
    let recovered: Int
    let errors: Int
    let mismatches: Int
    let retryMilliseconds: Double
  }

  let report: DeadlineReport?
  let scores: Scores
  let analyses: [MoveAnalysis]
  let milliseconds: [Double]
}

extension Match {
  func skillGame(
    style: ProxyStyle = .ladder, seat: Player = .blue, analysis: SkillGame.Analysis = .offline,
    analyser: MoveAnalyser = .reference
  )
    async throws -> SkillGame
  {
    var random = RandomStream(seed: seed)
    var position = Position()
    var analyses = [MoveAnalysis]()
    var times = [Double]()
    var history = DecisionHistory(human: seat)
    while let player = position.turn {
      let policy: ProxyStyle = player == seat ? style : .ladder
      let move = try await policy.move(
        in: position, seat: player, level: levels[player], gameSeed: seed, seed: random.next())
      if analysis == .training || (analysis != .disabled && player == seat) {
        let start = ContinuousClock.now
        if analysis == .live {
          let request = history.remember(move, before: position)
          let result = try await request.evaluate(using: analyser)
          history.resolve(request.index, result: result)
        } else if let decision = try await analysis.evaluate(move, in: position, using: analyser) {
          analyses.append(decision)
        }
        times.append(start.duration(to: .now).milliseconds)
      }
      try position.play(move)
    }
    var report: SkillGame.DeadlineReport?
    if analysis == .live {
      let timeouts = history.failures.values.count { $0 == .timeout }
      let start = ContinuousClock.now
      if history.hasTimeouts {
        history = try await history.settling(
          using: analyser, budget: DecisionHistory.settlementBudget / 4)
      }
      report = .init(
        decisions: times.count, timeouts: timeouts, recovered: history.recoveredTimeouts.count,
        errors: history.failures.values.count { $0 == .analysisError },
        mismatches: history.failures.values.count { $0 == .verificationMismatch },
        retryMilliseconds: timeouts == 0 ? 0 : start.duration(to: .now).milliseconds)
      analyses = history.completed
    }
    return SkillGame(
      report: report, scores: position.finalScores!, analyses: analyses, milliseconds: times)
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
        levels.sort()
        let size = Player.allCases.count
        for boundary in stride(from: size, to: levels.count, by: size) {
          let neighborhood = (boundary - size / 2)..<(boundary + size / 2)
          levels[neighborhood].shuffle(using: &stream)
        }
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

  static func sampledSeat(at index: Int, gamesPerRound: Int) -> Player {
    Player.allCases[(index / gamesPerRound) % Player.allCases.count]
  }

  struct Observation: Codable, Sendable {
    let level: Level
    let seat: Player
    let analyses: [MoveAnalysis]
  }

  static func collect(
    rounds: Int, seed: UInt64, analyser: MoveAnalyser = .reference, benchmark: Bool = false
  )
    async throws -> [Observation]
  {
    let matches = schedule(rounds: rounds, seed: seed)
    print("analyser", analyser.identifier)
    let workers = benchmark ? 1 : SkillWorkers.limit
    let gamesPerRound = matches.count / rounds
    let games = try await SkillWorkers.map(
      Array(matches.enumerated()), workers: workers,
      progress: { done, total in
        if done.isMultiple(of: max(1, total / 16)) {
          print("completed", done, "of", total, "games")
        }
      },
      operation: { index, match in
        try await match.skillGame(
          seat: sampledSeat(at: index, gamesPerRound: gamesPerRound),
          analysis: benchmark ? .interactive : .training, analyser: analyser)
      })
    let times = games.flatMap(\.milliseconds).sorted()
    print("games", games.count, "workers", workers)
    if benchmark {
      let completed = games.reduce(0) { $0 + $1.analyses.count }
      print("completed", completed, "deadline misses", times.count - completed)
    }
    print(
      "analysis decisions", times.count, "p50/p95/p99/max ms",
      [
        times[times.count / 2], times[times.count * 95 / 100],
        times[times.count * 99 / 100], times.last!,
      ].map { String(format: "%.4f", $0) })
    return zip(matches, games).flatMap { match, game in
      Player.allCases.compactMap { seat -> Observation? in
        let decisions = game.analyses.filter { $0.player == seat }
        guard !decisions.isEmpty else { return nil }
        return Observation(level: match.levels[seat], seat: seat, analyses: decisions)
      }
    }
  }
}
