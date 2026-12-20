import Foundation
import KadoAI
import KadoNeural
import KadoRules

@main
struct ReleaseReplay {
  struct Probe: Decodable {
    let game: Int
    let gameSeed: UInt64?
    let record: GameRecord
    let ply: Int
    let seed: UInt64
    let expected: Int
  }

  struct Result: Encodable {
    let game: Int
    let ply: Int
    let seed: UInt64
    let seat: Player
    let move: Int
    let milliseconds: Double
    let reports: Int
  }

  enum Failure: Error {
    case invalidProbe, invalidReport, missingDecision
  }

  static func wire(_ move: Move) -> Int {
    let index = move.piece.orientations.firstIndex(of: move.orientation)!
    return Int(move.piece.rawValue) << 12 | index << 9 | (move.origin.row * 20 + move.origin.column)
  }

  static func run(_ probe: Probe, with opponent: Opponent) async throws -> Result {
    let board = try probe.record.replay()
    guard let player = board.turn, probe.ply == probe.record.moves.count else {
      throw Failure.invalidProbe
    }
    if let gameSeed = probe.gameSeed {
      guard
        opponent.level.decisionSeed(gameSeed: gameSeed, afterPlacements: probe.ply) == probe.seed
      else { throw Failure.invalidProbe }
    }
    var reports = 0
    var progress = 0.0
    var choice: Move?
    let start = ContinuousClock.now
    for try await event in opponent.thinking(in: board, seed: probe.seed) {
      guard choice == nil, (progress...1).contains(event.progress) else {
        throw Failure.invalidReport
      }
      progress = event.progress
      switch event {
      case .snapshot(let snapshot):
        guard (1...3).contains(snapshot.candidates.count),
          snapshot.candidates.allSatisfy({ board.isLegal($0.move) })
        else { throw Failure.invalidReport }
        reports += 1
      case .decision(let move):
        guard let move else { throw Failure.missingDecision }
        choice = move
      }
    }
    let elapsed = start.duration(to: .now)
    guard let choice, board.isLegal(choice) else { throw Failure.missingDecision }
    let code = wire(choice)
    return Result(
      game: probe.game, ply: probe.ply, seed: probe.seed, seat: player, move: code,
      milliseconds: elapsed / .milliseconds(1), reports: reports)
  }

  static func main() async throws {
    let args = CommandLine.arguments
    let cpuOnly = args.count == 4 && args[3] == "--cpu"
    guard args.count == 3 || cpuOnly, let value = Int(args[1]), [29, 30].contains(value),
      let level = Level(rawValue: value)
    else { throw Failure.invalidProbe }
    let network = try await KadoNetwork.prewarm(cpuOnly: value == 29 || cpuOnly)
    let mismatches = try await network.withOpponents(parallelism: 1) {
      try await Opponent.$offlineSkillCalibration.withValue(true) {
        let data = try Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe)
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let opponent = Opponent(level: level)
        var differences = 0
        for line in data.split(separator: 10) {
          let request = try decoder.decode(Probe.self, from: line)
          let result = try await run(request, with: opponent)
          if result.move != request.expected {
            differences += 1
            let description =
              "game=\(request.game) ply=\(request.ply) expected=\(request.expected) actual=\(result.move)\n"
            try FileHandle.standardError.write(contentsOf: Data(description.utf8))
          }
          var row = try encoder.encode(result)
          row.append(10)
          try FileHandle.standardOutput.write(contentsOf: row)
        }
        return differences
      }
    }
    if mismatches != 0 { exit(2) }
  }
}
