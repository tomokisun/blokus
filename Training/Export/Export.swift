import Foundation
import KadoAI
import KadoNeural
import KadoRules

enum ExportError: Error, CustomStringConvertible {
  case invalidArguments
  case missingDecision
  case invalidRecord

  var description: String {
    switch self {
    case .invalidArguments: Export.usage
    case .missingDecision: "The teacher returned no placement for an active seat."
    case .invalidRecord: "Unexpected record sequence, geometry or final scores."
    }
  }
}

struct TrainingGame: Codable, Sendable {
  let index: Int
  let levels: Seats<Level>
  let record: GameRecord
  let scores: Scores

  @concurrent
  static func generate(index: Int, seed: UInt64, neural: Bool) async throws -> TrainingGame {
    let lineups =
      neural
      ? [
        [26, 25, 26, 25], [25, 26, 24, 26], [26, 25, 23, 24], [26, 26, 26, 26],
        [25, 26, 26, 24], [26, 22, 25, 26], [24, 24, 26, 26], [26, 25, 26, 26],
      ]
      : [
        [24, 23, 22, 23], [23, 21, 24, 22], [24, 23, 24, 21], [22, 23, 23, 21],
        [23, 24, 22, 24], [23, 23, 22, 23], [24, 21, 23, 21], [24, 24, 23, 23],
      ]
    let group = lineups[(index / 4) % lineups.count]
    func level(_ seat: Int) -> Level { Level(rawValue: group[(seat + index) % 4])! }
    let seats = Seats(blue: level(0), yellow: level(1), red: level(2), green: level(3))
    var random = RandomStream(seed: seed &+ UInt64(index))
    var game = Game()
    while let mover = game.position.turn {
      let teacher = Opponent(level: seats[mover])
      guard let move = try await teacher.teachingMove(in: game.position, seed: random.next()) else {
        throw ExportError.missingDecision
      }
      try game.play(move)
    }
    guard let scores = game.position.finalScores else { throw ExportError.invalidRecord }
    return TrainingGame(index: index, levels: seats, record: game.record, scores: scores)
  }
}

@main
struct Export {
  static let usage = """
    KadoTraining selfplay <games> <seed> <games.jsonl>
    KadoTraining neural <games> <seed> <games.jsonl>
    KadoTraining encode <games.jsonl> <positions.bin>
    KadoTraining ownership <games.jsonl> <owners.bin>
    """

  static func main() async {
    do {
      try await run(Array(CommandLine.arguments.dropFirst()))
    } catch {
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      exit(EXIT_FAILURE)
    }
  }

  private static func run(_ args: [String]) async throws {
    if args == ["--help"] {
      print(usage)
      return
    }
    if args.count == 3, args[0] == "encode" || args[0] == "ownership" {
      let source = URL(fileURLWithPath: args[1])
      let output = URL(fileURLWithPath: args[2])
      if args[0] == "encode" {
        try Dataset.write(from: source, to: output)
      } else {
        try Ownership.write(from: source, to: output)
      }
      return
    }
    guard args.count == 4, ["neural", "selfplay"].contains(args[0]),
      let count = Int(args[1]), count > 0, let seed = UInt64(args[2])
    else { throw ExportError.invalidArguments }
    let output = URL(fileURLWithPath: args[3])
    if args[0] == "neural" {
      let network = try await KadoNetwork.prewarm(cpuOnly: true)
      try await network.withOpponents(parallelism: 4) {
        try await generate(count: count, seed: seed, url: output, neural: true)
      }
    } else {
      try await generate(count: count, seed: seed, url: output, neural: false)
    }
  }

  static func generate(count: Int, seed: UInt64, url: URL, neural: Bool) async throws {
    let workers = min(neural ? 4 : 12, ProcessInfo.processInfo.activeProcessorCount, count)
    let start = ContinuousClock.now
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try Data().write(to: url, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }
    var decisions = 0
    var pending = [Int: TrainingGame]()
    var written = 0
    try await withThrowingTaskGroup(of: TrainingGame.self) { group in
      for index in 0..<workers {
        group.addTask { try await TrainingGame.generate(index: index, seed: seed, neural: neural) }
      }
      var next = workers
      while let game = try await group.next() {
        pending[game.index] = game
        if next < count {
          let index = next
          group.addTask {
            try await TrainingGame.generate(index: index, seed: seed, neural: neural)
          }
          next += 1
        }
        while let current = pending.removeValue(forKey: written) {
          var bytes = try encoder.encode(current)
          bytes.append(10)
          try file.write(contentsOf: bytes)
          written += 1
          decisions += current.record.moves.count
          if written.isMultiple(of: 128) || written == count {
            let line =
              "games \(written) moves \(decisions) workers \(workers) elapsed \(start.duration(to: .now))\n"
            try FileHandle.standardError.write(contentsOf: Data(line.utf8))
          }
        }
      }
    }
  }
}
