import Foundation
import KadoAI
import KadoMatchmaking
import KadoNeural
import KadoRules

enum CalibrationError: Error, CustomStringConvertible {
  case missingMove
  case insufficientResults
  case invalidArguments
  case nonIncreasingRatings
  case unfittedAnalyser

  var description: String {
    switch self {
    case .invalidArguments:
      RunOptions.usage + "\n" + TableTrial.usage + "\n" + NeuralExperiment.usage
    case .unfittedAnalyser:
      "The compiled mapping uses \(GamePerformance.analyserID). Refit for this analyser and rebuild."
    case .missingMove: "The opponent failed to produce a legal move on an active turn."
    case .insufficientResults:
      "The fit is inconclusive. Increase the round count or adjust the level settings."
    case .nonIncreasingRatings: "The measured ratings must increase from level one at 800."
    }
  }
}

struct RunOptions {
  enum Action: String {
    case calibrate, rate, tune, validate, benchmark, duel
    case ceiling
    case refineNormal = "refine-normal"
    case validateLadder = "validate-ladder"
    case validateCeiling = "validate-ceiling"
    case benchmarkSkill = "benchmark-skill"
    case fitSkill = "fit-skill"
    case validateSkill = "validate-skill"
    case validateMeasuring = "validate-measuring"
    case validateLive = "validate-live"
    case measureLive = "measure-live"
  }

  static let analysers = [MoveAnalyser.reference, .territory]
  static let usage = """
    Usage: KadoCalibration [calibrate|rate|duel|benchmark|tune|refine-normal|validate|ceiling|validate-ladder|validate-ceiling <count> <seed>]
           KadoCalibration fit-skill|validate-skill|validate-measuring|validate-live|measure-live|benchmark-skill <count> <seed> [analyser-id]
    Analysers: \(analysers.map(\.identifier).joined(separator: ", "))
    """
  let action: Action
  let count: Int
  let seed: UInt64
  let analyser: MoveAnalyser

  init(_ arguments: [String]) throws(CalibrationError) {
    if arguments.isEmpty {
      action = .calibrate
      count = 64
      seed = 20_261_218
      analyser = .reference
      return
    }
    guard (3...4).contains(arguments.count), let action = Action(rawValue: arguments[0]),
      let count = Int(arguments[1]), count > 0, let seed = UInt64(arguments[2])
    else { throw .invalidArguments }
    if arguments.count == 4 {
      guard [.fitSkill, .validateSkill, .validateMeasuring, .benchmarkSkill].contains(action),
        let selected = Self.analysers.first(where: { $0.identifier == arguments[3] })
      else { throw .invalidArguments }
      analyser = selected
    } else {
      analyser = .reference
    }
    self.action = action
    self.count = count
    self.seed = seed
  }
}

@main
enum Command {
  static func main() async {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments == ["--help"] {
      print(RunOptions.usage)
      print(TableTrial.usage)
      print(NeuralExperiment.usage)
      return
    }
    do {
      if arguments.first == "table" {
        try await TableTrial(Array(arguments.dropFirst())).run()
      } else if arguments.first == "neural" {
        try await NeuralExperiment(Array(arguments.dropFirst())).run()
      } else {
        let options = try RunOptions(arguments)
        switch options.action {
        case .rate, .calibrate, .duel, .benchmark, .ceiling, .validateLadder, .validateCeiling,
          .fitSkill, .validateSkill, .validateMeasuring, .validateLive, .measureLive,
          .benchmarkSkill:
          let model = try await KadoNetwork.prewarm(cpuOnly: false, parallelism: SkillWorkers.limit)
          try await model.withOpponents(parallelism: SkillWorkers.limit) { try await run(options) }
        case .tune, .refineNormal, .validate:
          try await run(options)
        }
      }
    } catch {
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      exit(EXIT_FAILURE)
    }
  }

  private static func run(_ options: RunOptions) async throws {
    let workers = SkillWorkers.limit
    let start = ContinuousClock.now
    let seed = options.seed
    let count = options.count
    let scale = LevelScale(ratings: Level.allCases.map(\.elo))!
    switch options.action {
    case .validateSkill, .validateMeasuring, .validateLive, .measureLive:
      let short = [.validateMeasuring, .measureLive].contains(options.action)
      let live = [.validateLive, .measureLive].contains(options.action)
      try await SkillSimulation.validate(
        repetitions: count, seed: seed, analyser: options.analyser,
        games: short ? PlayerProfile.measuringGames : SkillSimulation.games, live: live)
    case .fitSkill:
      try await SkillCalibration.run(rounds: count, seed: seed, analyser: options.analyser)
    case .benchmarkSkill:
      _ = try await SkillGames.collect(
        rounds: count, seed: seed, analyser: options.analyser, benchmark: true)
    case .benchmark:
      try await Benchmark.run(games: count, seed: seed)
    case .duel:
      let matches = SelfPlay.challenge(rounds: count, seed: seed)
      let scores = try await SelfPlay.play(matches, workers: workers)
      reportChallenge(matches: matches, scores: scores)
    case .rate, .calibrate:
      let fit = try await rate(rounds: count, seed: seed, workers: workers)
      if options.action == .calibrate {
        guard fit.supportsExtension(after: SelfPlay.anchors.count) else {
          throw CalibrationError.insufficientResults
        }
        guard let scale = LevelScale(ratings: fit.rounded) else {
          throw CalibrationError.nonIncreasingRatings
        }
        let offsets = Dictionary(uniqueKeysWithValues: TableMode.allCases.map { ($0, $0.offsets) })
        try write(scale: scale, offsets: offsets)
      }
    case .refineNormal:
      let tuner = TableTuner(scale: scale, workers: workers)
      let chosen = try await tuner.refineNormal(games: count, seed: seed)
      var offsets = Dictionary(uniqueKeysWithValues: TableMode.allCases.map { ($0, $0.offsets) })
      offsets[.normal] = chosen
      try write(scale: scale, offsets: offsets)
    case .ceiling:
      try await TableTuner(scale: scale, workers: workers).screenCeiling(games: count, seed: seed)
    case .validateCeiling:
      try await TableTuner(scale: scale, workers: workers).validateLadder(
        games: count, seed: seed, levels: [.strongest], modes: [.relief, .normal])
    case .validateLadder:
      try await TableTuner(scale: scale, workers: workers).validateLadder(games: count, seed: seed)
    case .tune:
      try await generate(
        ratings: Level.allCases.map(\.elo), seed: seed, workers: workers, validationGames: count)
    case .validate:
      let tuner = TableTuner(scale: scale, workers: workers)
      var stream = RandomStream(seed: seed)
      for mode in TableMode.allCases {
        try await tuner.validate(mode, offsets: mode.offsets, games: count, seed: stream.next())
      }
    }
    print("total", start.duration(to: .now))
  }

  private static func reportChallenge(matches: [Match], scores: [Scores]) {
    let record = Matchup(
      .strongest, against: SelfPlay.anchors.last!, matches: matches, scores: scores)
    var first = 0
    var outright = 0
    for (match, final) in zip(matches, scores) {
      let top = Player.allCases.first { match.levels[$0] == .strongest }!
      if final.place(of: top) == .first { first += 1 }
      if Player.allCases.allSatisfy({ $0 == top || final[top] > final[$0] }) { outright += 1 }
    }
    print("games", matches.count, "outright first", outright, "including ties", first)
    print("pairwise W/D/L", record.wins, record.draws, record.losses)
    print("points", record.rate, "mean margin", record.meanMargin)
    print("Elo gap", record.gap, "game SE", record.error)
  }

  private static func rate(rounds: Int, seed: UInt64, workers: Int) async throws -> RatingFit {
    let matches = SelfPlay.schedule(rounds: rounds, seed: seed)
    let start = ContinuousClock.now
    let scores = try await Opponent.$offlineSkillCalibration.withValue(Level.strongest.isLongThink)
    {
      try await SelfPlay.play(matches, workers: workers)
    }
    let fit = try BradleyTerry.fit(
      matches: matches, scores: scores, anchors: SelfPlay.anchors.map(\.elo))
    print("games", matches.count, "workers", workers, "elapsed", start.duration(to: .now))
    print("levels", fit.rounded)
    print("gaps", fit.gaps)
    print("game-clustered gap SE", fit.gapErrors.map { String(format: "%.2f", $0) })
    for index in SelfPlay.anchors.count..<Level.allCases.count {
      let high = Level.allCases[index]
      let low = Level.allCases[index - 1]
      let record = Matchup(high, against: low, matches: matches, scores: scores)
      print(
        high.rawValue, "vs", low.rawValue, "W/D/L", record.wins, record.draws, record.losses,
        "points", record.rate)
    }
    return fit
  }

  private static func generate(ratings: [Int], seed: UInt64, workers: Int, validationGames: Int)
    async throws
  {
    guard let scale = LevelScale(ratings: ratings) else {
      throw CalibrationError.nonIncreasingRatings
    }
    let tuner = TableTuner(scale: scale, workers: workers)
    var random = RandomStream(seed: seed ^ 0xa3b4_4dd4_f261_8e19)
    var offsets = [TableMode: TableOffsets]()
    for mode in TableMode.allCases {
      let choice = try await tuner.tune(mode, seed: random.next())
      offsets[mode] = choice
      try await tuner.validate(mode, offsets: choice, games: validationGames, seed: random.next())
    }
    try write(scale: scale, offsets: offsets)
  }

  private static func write(scale: LevelScale, offsets: [TableMode: TableOffsets]) throws {
    let source = swiftSource(scale: scale, offsets: offsets)
    let path = URL.currentDirectory().appending(path: "Sources/KadoMatchmaking/Calibrated.swift")
    try source.write(to: path, atomically: true, encoding: .utf8)
    print("wrote", path.lastPathComponent)
  }

  static func swiftSource(scale: LevelScale, offsets: [TableMode: TableOffsets]) -> String {
    let rows = stride(from: 0, to: scale.ratings.count, by: 10).map { index in
      let values = scale.ratings[index...].prefix(10).map(String.init).joined(separator: ", ")
      return "      \(values),"
    }
    let cases = TableMode.allCases.map { mode in
      let seats = offsets[mode]!
      return
        "    case .\(mode.rawValue): TableOffsets(rival: \(seats.rival), firstOther: \(seats.firstOther), secondOther: \(seats.secondOther))"
    }
    return """
      extension LevelScale {
        static let calibrated = LevelScale(
          ratings: [
      \(rows.joined(separator: "\n"))
          ])!
      }

      extension TableMode {
        public var offsets: TableOffsets {
          switch self {
      \(cases.joined(separator: "\n"))
          }
        }
      }

      """
  }
}
