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
  let levels: Seats<Int>
  let record: GameRecord
  let scores: Scores

  @concurrent
  static func generate(index: Int, seed: UInt64, teachers: Teachers) async throws -> TrainingGame {
    let seats = teachers.lineup(index: index)
    var random = RandomStream(seed: seed &+ UInt64(index))
    var game = Game()
    while let mover = game.position.turn {
      guard
        let move = try await teachers.move(
          for: seats[mover], in: game.position, seed: random.next())
      else {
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
    KadoTraining trees <games> <seed> <games.jsonl> <checkpoint.aimodel>
    KadoTraining differential <games.jsonl> <positions.kadx>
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
    if args.count == 3, args[0] == "differential" {
      try Differential.write(from: URL(fileURLWithPath: args[1]), to: URL(fileURLWithPath: args[2]))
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
    guard
      (args.count == 4 && ["neural", "selfplay"].contains(args[0]))
        || (args.count == 5 && args[0] == "trees"),
      let count = Int(args[1]), count > 0, let seed = UInt64(args[2])
    else { throw ExportError.invalidArguments }
    let output = URL(fileURLWithPath: args[3])
    if args[0] == "trees" {
      let network = try await KadoNetwork.prewarm(cpuOnly: true, parallelism: 4)
      let candidate = try await KadoNetwork.prewarm(
        cpuOnly: true, asset: URL(fileURLWithPath: args[4]), parallelism: 4)
      try await network.withOpponents(parallelism: 4) {
        try await InferenceSession.withSession(using: candidate, parallelism: 4) { model in
          try await generate(count: count, seed: seed, url: output, teachers: .trees(model))
        }
      }
    } else if args[0] == "neural" {
      let network = try await KadoNetwork.prewarm(cpuOnly: true, parallelism: 4)
      try await network.withOpponents(parallelism: 4) {
        try await generate(count: count, seed: seed, url: output, teachers: .neural)
      }
    } else {
      try await generate(count: count, seed: seed, url: output, teachers: .search)
    }
  }

  static func generate(count: Int, seed: UInt64, url: URL, teachers: Teachers) async throws {
    let workers = min(teachers.workerLimit, ProcessInfo.processInfo.activeProcessorCount, count)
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
        group.addTask {
          try await TrainingGame.generate(index: index, seed: seed, teachers: teachers)
        }
      }
      var next = workers
      while let game = try await group.next() {
        pending[game.index] = game
        if next < count {
          let index = next
          group.addTask {
            try await TrainingGame.generate(index: index, seed: seed, teachers: teachers)
          }
          next += 1
        }
        while let current = pending.removeValue(forKey: written) {
          var bytes = try encoder.encode(current)
          bytes.append(10)
          try file.write(contentsOf: bytes)
          written += 1
          decisions += current.record.moves.count
          if written.isMultiple(of: 64) || written == count {
            let line =
              "games \(written) moves \(decisions) workers \(workers) elapsed \(start.duration(to: .now))\n"
            try FileHandle.standardError.write(contentsOf: Data(line.utf8))
          }
        }
      }
    }
  }
}
