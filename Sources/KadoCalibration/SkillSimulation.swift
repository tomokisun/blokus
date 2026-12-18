import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct SkillSimulation: Sendable {
  static let games = PlayerProfile.measuringGames + 20
  private static let scale = LevelScale(ratings: Level.allCases.map(\.elo))!

  let proxy: ProxyRating
  let seed: UInt64
  let analyser: MoveAnalyser
  let live: Bool

  init(proxy: ProxyRating, seed: UInt64, analyser: MoveAnalyser = .reference, live: Bool = false) {
    self.proxy = proxy
    self.seed = seed
    self.analyser = analyser
    self.live = live
  }

  struct Step: Sendable, Codable {
    let seating: Seating
    let error: Double
    let baselineError: Double
    let performanceError: Double?
    let change: Double
    let rivalDifference: Int
    let normalScores: Scores?
    let baselineNormalScores: Scores?
    let report: SkillGame.DeadlineReport?
  }

  struct Run: Sendable, Codable {
    let proxy: ProxyRating
    let steps: [Step]
  }

  func play(games: Int = games) async throws -> Run {
    var adaptive = PlayerProfile()
    var baseline = PlayerProfile()
    var random = RandomStream(seed: seed)
    var deal = RandomStream(seed: seed ^ 0x72c3_0b4e_7e16_471d)
    var seats = SeatCycle(using: &deal)
    var steps = [Step]()
    for _ in 0..<games {
      let gameSeed = random.next()
      let seating = seats.deal(using: &deal)
      let table = adaptive.nextTable.assigning(seating)
      let comparison = baseline.nextTable.assigning(seating)
      let game = try await play(table, seed: gameSeed, analyze: true)
      let scores: Scores
      if table == comparison {
        scores = game.scores
      } else {
        scores = try await play(comparison, seed: gameSeed, analyze: false).scores
      }
      let normal = adaptive.tableMode == .normal && !adaptive.isMeasuring
      let baselineNormal = baseline.tableMode == .normal && !baseline.isMeasuring
      let change = adaptive.finish(game.scores, against: table, analyses: game.analyses)
      baseline.finish(scores, against: comparison)
      let performance = GamePerformance(analyses: game.analyses, for: seating.human)
      let ideal = Self.scale.table(
        at: proxy.elo, offsets: adaptive.tableMode.offsets(at: proxy.elo))
      steps.append(
        Step(
          seating: seating,
          error: adaptive.ratingEstimate - proxy.elo,
          baselineError: baseline.ratingEstimate - proxy.elo,
          performanceError: performance.map { $0.rating - proxy.elo }, change: change.delta,
          rivalDifference: adaptive.nextTable.rival.rawValue - ideal.rival.rawValue,
          normalScores: normal ? game.scores : nil,
          baselineNormalScores: baselineNormal ? scores : nil, report: game.report))
    }
    return Run(proxy: proxy, steps: steps)
  }

  private func play(_ table: ComputerTable, seed: UInt64, analyze: Bool) async throws -> SkillGame {
    let levels = Fixture(proxy: proxy.level, table: table).levels
    return try await Match(levels: levels, seed: seed).skillGame(
      style: proxy.style, seat: table.human,
      analysis: analyze ? (live ? .live : .offline) : .disabled,
      analyser: analyser)
  }

  static func validate(
    repetitions: Int, seed: UInt64, analyser: MoveAnalyser, games: Int = Self.games,
    live: Bool = false
  ) async throws {
    guard analyser.identifier == GamePerformance.analyserID else {
      throw CalibrationError.unfittedAnalyser
    }
    print("analyser", analyser.identifier)
    if live {
      print(
        "analysis deadline ms 250, shared retry budget ms",
        Int((DecisionHistory.settlementBudget / 4).milliseconds.rounded()))
    }
    var stream = RandomStream(seed: seed)
    var simulations = [Self]()
    let referenceRounds = max(32, 16 * repetitions)
    print("workers", SkillWorkers.limit, "games per run", games, "runs per proxy", repetitions)
    for style in ProxyStyle.allCases {
      let ratings = try await ProxyRating.measure(
        style: style, rounds: referenceRounds, seed: stream.next())
      for proxy in ratings {
        for _ in 0..<repetitions {
          simulations.append(
            Self(proxy: proxy, seed: stream.next(), analyser: analyser, live: live))
        }
      }
    }
    simulations.shuffle(using: &stream)
    let runs = try await SkillWorkers.map(
      simulations,
      progress: { completed, total in
        if completed.isMultiple(of: max(1, total / 10)) {
          print("completed", completed, "of", total, "paired runs")
        }
      },
      operation: { try await $0.play(games: games) })
    SkillReport(runs: runs).printResults()
    if let file = ProcessInfo.processInfo.environment["KADO_SKILL_RESULTS"] {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      try encoder.encode(runs).write(to: URL(filePath: file), options: .atomic)
    }
  }
}
