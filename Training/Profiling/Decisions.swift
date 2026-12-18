import Darwin
import Foundation
import KadoAI
import KadoNeural
import KadoRules

enum Decisions {
  struct Output: Codable {
    let game: Int
    let ply: Int
    let level: Int
    let seed: UInt64
    let move: Move
    let reference: MoveAnalysis
    let territory: MoveAnalysis
  }

  struct Settings: Sendable {
    let first: Int
    let count: Int
    let seed: UInt64
    let cpuOnly: Bool
    let games: URL
    let directory: URL

    init(_ arguments: [String]) throws {
      guard arguments.count == 6,
        let start = Int(arguments[0]), start >= 0,
        let count = Int(arguments[1]), count > 0,
        let seed = UInt64(arguments[2]), ["cpu", "default"].contains(arguments[3])
      else { throw ExportError.invalidArguments }
      first = start
      self.count = count
      self.seed = seed
      cpuOnly = arguments[3] == "cpu"
      games = URL(fileURLWithPath: arguments[4])
      directory = URL(fileURLWithPath: arguments[5])
    }
  }

  #if X1_METERS
    private static func profile<T: Sendable>(
      _ file: FileHandle, index: Int, stage: String, run: @Sendable () async throws -> T
    ) async throws -> T {
      let meter = PhaseMeter()
      let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
      let value = try await PhaseMeter.$current.withValue(meter) { try await run() }
      let time = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start
      let numbers = (meter.read() + [time]).map(String.init).joined(separator: ",")
      try file.write(contentsOf: Data("\(index),\(stage),\(numbers)\n".utf8))
      return value
    }
  #endif

  static func run(_ arguments: [String]) async throws {
    let settings = try Settings(arguments)
    let network = try await KadoNetwork.prewarm(cpuOnly: settings.cpuOnly)
    try await network.withOpponents(parallelism: 1) {
      try await replay(settings)
    }
  }

  private static func file(_ url: URL) throws -> FileHandle {
    try Data().write(to: url, options: .withoutOverwriting)
    return try FileHandle(forWritingTo: url)
  }

  private static func replay(_ settings: Settings) async throws {
    let corpus = try Data(contentsOf: settings.games, options: .mappedIfSafe)
    try FileManager.default.createDirectory(at: settings.directory, withIntermediateDirectories: true)
    let results = try file(settings.directory.appending(path: "decisions.jsonl"))
    defer { try? results.close() }
    let timings = try file(settings.directory.appending(path: "times.csv"))
    defer { try? timings.close() }
    try timings.write(contentsOf: Data("index,level,ply,move_ns,reference_ns,territory_ns,move_cpu,reference_cpu,territory_cpu\n".utf8))
    #if X1_METERS
      let phases = try file(settings.directory.appending(path: "phases.csv"))
      defer { try? phases.close() }
    #endif
    let decoder = JSONDecoder()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    var random = RandomStream(seed: settings.seed)
    var index = 0
    _ = Position().legalMoves()
    for line in corpus.split(separator: 10) {
      let game = try decoder.decode(TrainingGame.self, from: line)
      var board = Position()
      for (ply, recorded) in game.record.moves.enumerated() {
        let seed = random.next()
        if index >= settings.first {
          let level = Level(rawValue: index % 28 + 1)!
          let player = Opponent(level: level)
          let position = board
          let startCPU = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
          #if X1_METERS
            let choice = try await profile(phases, index: index, stage: "move") {
              try await Opponent.$offlineSkillCalibration.withValue(true) {
                try await player.chooseMove(in: position, seed: seed)
              }
            }
          #else
            let choice = try await Opponent.$offlineSkillCalibration.withValue(level.rawValue > 20) {
              try await player.chooseMove(in: position, seed: seed)
            }
          #endif
          let decided = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
          let decidedCPU = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          guard let move = choice, position.isLegal(move) else { throw ExportError.missingDecision }
          let beforeCPU = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          let before = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
          #if X1_METERS
            let reference = try await profile(phases, index: index, stage: "reference") {
              try await MoveAnalyser.reference.analyze(move, in: position, until: nil)
            }
          #else
            let reference = try await MoveAnalyser.reference.analyze(move, in: position, until: nil)
          #endif
          let middle = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
          let middleCPU = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          let last = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
          #if X1_METERS
            let territory = try await profile(phases, index: index, stage: "territory") {
              try await MoveAnalyser.territory.analyze(move, in: position, until: nil)
            }
          #else
            let territory = try await MoveAnalyser.territory.analyze(move, in: position, until: nil)
          #endif
          let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
          let endCPU = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          let output = Output(
            game: game.index, ply: ply, level: level.rawValue, seed: seed, move: move,
            reference: reference, territory: territory)
          var data = try encoder.encode(output)
          data.append(10)
          try results.write(contentsOf: data)
          let wall = [decided - start, middle - before, end - last]
          let cpu = [decidedCPU - startCPU, middleCPU - beforeCPU, endCPU - middleCPU]
          let fields = (wall + cpu).map(String.init).joined(separator: ",")
          let row = "\(index),\(level.rawValue),\(ply),\(fields)\n"
          try timings.write(contentsOf: Data(row.utf8))
        }
        try board.play(recorded)
        index += 1
        if index == settings.first + settings.count { return }
      }
      guard board.finalScores == game.scores else { throw ExportError.invalidRecord }
    }
    throw ExportError.invalidRecord
  }
}
