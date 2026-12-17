import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

enum CalibrationError: Error {
  case missingMove
  case insufficientResults
  case invalidArguments
  case nonIncreasingRatings
}

@main
enum Command {
  static func main() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    let action = args.first ?? "calibrate"
    let workers = ProcessInfo.processInfo.activeProcessorCount
    let start = ContinuousClock.now
    let seed: UInt64
    if args.isEmpty {
      seed = 20_261_218
    } else {
      guard args.count == 3, let value = UInt64(args[2]) else {
        print("Usage: KadoCalibration [calibrate|rate|benchmark|tune|validate <count> <seed>]")
        throw CalibrationError.invalidArguments
      }
      seed = value
    }
    let rounds = args.isEmpty ? 64 : Int(args[1]) ?? 0
    switch action {
    case "benchmark" where rounds > 0:
      try await Benchmark.run(games: rounds, seed: seed)
    case "rate", "calibrate":
      guard rounds > 0 else { throw CalibrationError.invalidArguments }
      let fit = try await rate(rounds: rounds, seed: seed, workers: workers)
      if action == "calibrate" {
        guard zip(fit.gaps, fit.gapErrors).allSatisfy({ Double($0.0) > 1.96 * $0.1 }) else {
          throw CalibrationError.insufficientResults
        }
        try await generate(
          ratings: fit.rounded, seed: seed, workers: workers, validationGames: 4096)
      }
    case "tune" where rounds > 0:
      try await generate(
        ratings: Level.allCases.map(\.elo), seed: seed, workers: workers, validationGames: rounds)
    case "validate" where rounds > 0:
      let scale = LevelScale(ratings: Level.allCases.map(\.elo))!
      let tuner = TableTuner(scale: scale, workers: workers)
      var stream = RandomStream(seed: seed)
      for mode in TableMode.allCases {
        try await tuner.validate(mode, offsets: mode.offsets, games: rounds, seed: stream.next())
      }
    default:
      throw CalibrationError.invalidArguments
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
      let values = scale.ratings[index..<(index + 10)].map(String.init).joined(separator: ", ")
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
