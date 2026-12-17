import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

enum CalibrationError: Error, CustomStringConvertible {
  case missingMove
  case insufficientResults
  case invalidArguments
  case nonIncreasingRatings

  var description: String {
    switch self {
    case .invalidArguments: RunOptions.usage
    case .missingMove: "The opponent failed to produce a legal move on an active turn."
    case .insufficientResults:
      "The fit is inconclusive. Increase the round count or adjust the level settings."
    case .nonIncreasingRatings: "The measured ratings must increase from level one at 800."
    }
  }
}

struct RunOptions {
  enum Action: String {
    case calibrate, rate, tune, validate, benchmark
    case benchmarkSkill = "benchmark-skill"
    case fitSkill = "fit-skill"
    case validateSkill = "validate-skill"
  }

  static let usage =
    "Usage: KadoCalibration [calibrate|rate|benchmark|tune|validate|benchmark-skill|fit-skill|validate-skill <count> <seed>]"
  let action: Action
  let count: Int
  let seed: UInt64

  init(_ arguments: [String]) throws(CalibrationError) {
    if arguments.isEmpty {
      action = .calibrate
      count = 64
      seed = 20_261_218
      return
    }
    guard arguments.count == 3, let action = Action(rawValue: arguments[0]),
      let count = Int(arguments[1]), count > 0, let seed = UInt64(arguments[2])
    else { throw .invalidArguments }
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
      return
    }
    do {
      try await run(RunOptions(arguments))
    } catch {
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      exit(EXIT_FAILURE)
    }
  }

  private static func run(_ options: RunOptions) async throws {
    let workers = ProcessInfo.processInfo.activeProcessorCount
    let start = ContinuousClock.now
    let seed = options.seed
    let count = options.count
    switch options.action {
    case .validateSkill:
      try await SkillSimulation.validate(repetitions: count, seed: seed)
    case .fitSkill:
      try await SkillCalibration.run(rounds: count, seed: seed)
    case .benchmarkSkill:
      _ = try await SkillGames.collect(rounds: count, seed: seed, benchmark: true)
    case .benchmark:
      try await Benchmark.run(games: count, seed: seed)
    case .rate, .calibrate:
      let fit = try await rate(rounds: count, seed: seed, workers: workers)
      if options.action == .calibrate {
        guard zip(fit.gaps, fit.gapErrors).allSatisfy({ Double($0.0) > 1.96 * $0.1 }) else {
          throw CalibrationError.insufficientResults
        }
        try await generate(
          ratings: fit.rounded, seed: seed, workers: workers, validationGames: 4096)
      }
    case .tune:
      try await generate(
        ratings: Level.allCases.map(\.elo), seed: seed, workers: workers, validationGames: count)
    case .validate:
      let scale = LevelScale(ratings: Level.allCases.map(\.elo))!
      let tuner = TableTuner(scale: scale, workers: workers)
      var stream = RandomStream(seed: seed)
      for mode in TableMode.allCases {
        try await tuner.validate(mode, offsets: mode.offsets, games: count, seed: stream.next())
      }
    }
    print("total", start.duration(to: .now))
  }

  private static func rate(rounds: Int, seed: UInt64, workers: Int) async throws -> RatingFit {
    let matches = SelfPlay.schedule(rounds: rounds, seed: seed)
    let start = ContinuousClock.now
    let scores = try await SelfPlay.play(matches, workers: workers)
    let fit = try BradleyTerry.fit(matches: matches, scores: scores)
    print("games", matches.count, "workers", workers, "elapsed", start.duration(to: .now))
    print("levels", fit.rounded)
    print("gaps", fit.gaps)
    print("game-clustered gap SE", fit.gapErrors.map { String(format: "%.2f", $0) })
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
        "    case .\(mode.rawValue): TableOffsets(rival: \(seats.rival), yellow: \(seats.yellow), green: \(seats.green))"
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
