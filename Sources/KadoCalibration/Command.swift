import Foundation
import KadoAI
import KadoRules

enum CalibrationError: Error {
  case missingMove
  case insufficientResults
  case invalidArguments
}

@main
enum Command {
  static func main() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count == 3, let rounds = Int(args[1]), rounds > 0,
      let seed = UInt64(args[2])
    else { throw CalibrationError.invalidArguments }
    if args[0] == "benchmark" {
      return try await Benchmark.run(games: rounds, seed: seed)
    }
    guard args[0] == "rate" else { throw CalibrationError.invalidArguments }
    let workers = ProcessInfo.processInfo.activeProcessorCount
    let matches = SelfPlay.schedule(rounds: rounds, seed: seed)
    let start = ContinuousClock.now
    let scores = try await SelfPlay.play(matches, workers: workers)
    let fit = try BradleyTerry.fit(matches: matches, scores: scores)
    print("games", matches.count, "workers", workers, "elapsed", start.duration(to: .now))
    print("levels", fit.rounded)
    print("gaps", fit.gaps)
    print("game-clustered gap SE", fit.gapErrors.map { Int($0.rounded()) })
    for level in Level.allCases {
      var values: [Int] = []
      for (match, final) in zip(matches, scores) {
        for player in Player.allCases where match.levels[player] == level {
          values.append(final[player])
        }
      }
      let average = Double(values.reduce(0, +)) / Double(values.count)
      print("level", level.rawValue, "scores", values.count, String(format: "%.2f", average))
    }
  }
}
