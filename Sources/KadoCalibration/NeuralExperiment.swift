import Darwin
import Foundation
import KadoAI
import KadoMatchmaking
import KadoNeural
import KadoRules

enum Entrant: Hashable, Sendable {
  case search(Level)
  case neural(NeuralLevel)
  case deep(DeepLevel)
  case baseline(DeepLevel)

  static let champion = Entrant.search(Level(rawValue: 24)!)

  init?(_ argument: String) {
    if let value = Int(argument), let level = Level(rawValue: value) {
      self = .search(level)
    } else if let level = NeuralLevel(rawValue: argument) {
      self = .neural(level)
    } else if let level = DeepLevel(rawValue: argument) {
      self = .deep(level)
    } else if argument.hasPrefix("base-"),
      let level = DeepLevel(rawValue: String(argument.dropFirst(5)))
    {
      self = .baseline(level)
    } else {
      return nil
    }
  }

  var isExperiment: Bool {
    if case .search = self { return false }
    return true
  }

  var budget: Duration {
    if case .search(let level) = self, level.isLongThink { return SearchLimit.longMoveBudget }
    if case .deep = self { return SearchLimit.longMoveBudget }
    if case .baseline = self { return SearchLimit.longMoveBudget }
    return SearchLimit.moveBudget
  }

  var name: String {
    switch self {
    case .search(let level): String(level.rawValue)
    case .neural(let level): level.rawValue
    case .deep(let level): level.rawValue
    case .baseline(let level): "base-" + level.rawValue
    }
  }

  func move(in position: Position, seed: UInt64, network: any PositionEvaluator) async throws
    -> Move?
  {
    switch self {
    case .search(let level):
      try await Opponent(level: level).chooseMove(in: position, seed: seed, parallelReplies: false)
    case .baseline(let tier):
      try await tier.chooseUsingRegisteredModel(in: position, seed: seed)
    case .deep(let tier):
      try await tier.chooseMove(in: position, seed: seed, evaluator: network)
    case .neural(let level):
      try await NeuralOpponent(level: level, evaluator: network).chooseMove(
        in: position, seed: seed)
    }
  }
}

struct NeuralExperiment {
  enum Mode: String {
    case rate, duel, table, benchmark, compare, seats, gate
  }

  static let usage = """
    KadoCalibration neural [--cpu] [--model <path.aimodel>] compare|seats|gate ...
    KadoCalibration neural --model <path.aimodel> benchmark ...
    KadoCalibration neural gate <rounds> <seed> <candidate> <previous>
    KadoCalibration neural rate <rounds> <seed>
    KadoCalibration neural duel <rounds> <seed> <candidate>
    KadoCalibration neural table <rounds> <seed> <blue> <yellow> <red> <green>
    KadoCalibration neural compare <rounds> <seed> <blue> <yellow> <red> <green>
    KadoCalibration neural seats <games> <seed> <blue> <yellow> <red> <green>
    Prefix a deep search with base- to evaluate it using the bundled checkpoint.
    Deep search: \(DeepLevel.allCases.map(\.rawValue).joined(separator: ", "))
    KadoCalibration neural benchmark <games> <seed> [candidates...]
    Candidates: \(NeuralLevel.allCases.map(\.rawValue).joined(separator: ", "))
    """
  let cpuOnly: Bool
  let asset: URL?
  let mode: Mode
  let count: Int
  let seed: UInt64
  let entrants: [Entrant]

  init(_ args: [String]) throws {
    var arguments = args
    cpuOnly = arguments.first == "--cpu"
    if cpuOnly { arguments.removeFirst() }
    if arguments.count >= 2, arguments[0] == "--model" {
      asset = URL(fileURLWithPath: arguments[1])
      arguments.removeFirst(2)
    } else {
      asset = nil
    }
    guard arguments.count >= 3, let mode = Mode(rawValue: arguments[0]),
      let count = Int(arguments[1]), count > 0, let seed = UInt64(arguments[2])
    else { throw CalibrationError.invalidArguments }
    let chosen = arguments.dropFirst(3).compactMap(Entrant.init)
    guard chosen.count == arguments.count - 3 else { throw CalibrationError.invalidArguments }
    if cpuOnly, ![.compare, .seats, .gate].contains(mode) {
      throw CalibrationError.invalidArguments
    }
    if asset != nil {
      guard [.compare, .seats, .gate, .benchmark].contains(mode),
        chosen.contains(where: \.isExperiment),
        mode != .benchmark || chosen.allSatisfy(\.isExperiment)
      else { throw CalibrationError.invalidArguments }
    }
    switch mode {
    case .rate where !chosen.isEmpty, .duel where chosen.count != 1, .table where chosen.count != 4,
      .compare where chosen.count != 4, .seats where chosen.count != 4:
      throw CalibrationError.invalidArguments
    default: break
    }
    if mode == .gate {
      guard count.isMultiple(of: 4), chosen.count == 2, case .deep = chosen[0],
        case .search(let previous) = chosen[1], previous.rawValue >= 26
      else { throw CalibrationError.invalidArguments }
    }
    if mode == .duel, case .search = chosen[0] { throw CalibrationError.invalidArguments }
    self.mode = mode
    self.count = count
    self.seed = seed
    entrants = chosen.isEmpty ? NeuralLevel.allCases.map(Entrant.neural) : chosen
  }

  func schedule() -> [NeuralTable] {
    var random = RandomStream(seed: seed)
    var tables: [NeuralTable] = []
    for round in 0..<count {
      var groups: [[Entrant]] = []
      switch mode {
      case .benchmark: break
      case .seats: tables.append(NeuralTable(seats: entrants, seed: random.next()))
      case .compare, .table: groups = [entrants]
      case .duel: groups = [[entrants[0], .champion, .champion, .champion]]
      case .gate:
        guard case .search(let previous) = entrants[1] else { preconditionFailure() }
        var group = [entrants[0], entrants[1], entrants[1], entrants[1]]
        if round % 4 >= 2 { group[2] = .search(Level(rawValue: previous.rawValue - 1)!) }
        if round % 4 == 3 { group[3] = .search(Level(rawValue: previous.rawValue - 2)!) }
        group.swapAt(1, 1 + random.index(below: 3))
        group.swapAt(2, 2 + random.index(below: 2))
        groups = [group]
      case .rate:
        for index in entrants.indices {
          let anchor = Level(rawValue: 22 + random.index(below: 2))!
          var group: [Entrant] = [
            entrants[index], entrants[(index + 1) % entrants.count], .champion, .search(anchor),
          ]
          group.swapAt(1, 1 + random.index(below: 3))
          group.swapAt(2, 2 + random.index(below: 2))
          groups.append(group)
        }
      }
      for var group in groups {
        for _ in 0..<4 {
          tables.append(NeuralTable(seats: group, seed: random.next()))
          group.append(group.removeFirst())
        }
      }
    }
    return tables
  }

  @concurrent
  func run() async throws {
    let start = ContinuousClock.now
    if mode == .gate || mode == .compare || mode == .seats {
      try await fixedWork(start: start)
      print("elapsed", start.duration(to: .now))
      return
    }
    if mode == .benchmark {
      try await benchmark()
    } else {
      let tables = schedule()
      let workers = min(4, SelfPlay.workerLimit, tables.count)
      let network = try await KadoNetwork.prewarm(cpuOnly: false, parallelism: workers)
      print("warmup", start.duration(to: .now), "games", tables.count, "workers", workers)
      let results = try await InferenceSession.withSession(using: network, parallelism: workers) {
        service in
        try await LiveOpponents.shared.withSession(service) {
          try await NeuralTable.play(tables, network: service, workers: workers)
        }
      }
      try NeuralResults(games: results).report(mode: mode, entrants: entrants)
    }
    print("elapsed", start.duration(to: .now))
  }

  private func fixedWork(start: ContinuousClock.Instant) async throws {
    let tables = schedule()
    let workers = min(SkillWorkers.limit, tables.count)
    let network = try await KadoNetwork.prewarm(cpuOnly: cpuOnly, parallelism: workers)
    let candidate: any PositionEvaluator
    if let asset {
      candidate = try await KadoNetwork.prewarm(
        cpuOnly: cpuOnly, asset: asset, parallelism: workers)
    } else {
      candidate = network
    }
    print(
      "warmup", start.duration(to: .now), "games", tables.count, "workers", workers, "cpuOnly",
      cpuOnly)
    let results = try await network.withOpponents(parallelism: workers) {
      try await InferenceSession.withSession(using: candidate, parallelism: workers) { service in
        try await Opponent.$offlineSkillCalibration.withValue(true) {
          try await NeuralTable.play(tables, network: service, workers: workers)
        }
      }
    }
    let measured = NeuralResults(games: results)
    try measured.report(mode: mode, entrants: entrants)
    if mode == .gate {
      for (game, table) in zip(results, tables) {
        let levels = game.seats.map(\.name).joined(separator: ",")
        let scores = Player.allCases.map { String(game.scores[$0]) }.joined(separator: ",")
        print("game", table.seed, levels, scores)
      }
    }
  }

  private func benchmark() async throws {
    var random = RandomStream(seed: seed)
    let positions = try await Benchmark.corpus(games: count, random: &random)
    let seeds = positions.map { _ in random.next() }
    for cpuOnly in [false, true] {
      let start = ContinuousClock.now
      let network = try await KadoNetwork.prewarm(cpuOnly: cpuOnly, asset: asset)
      print("cpuOnly", cpuOnly, "warmup", start.duration(to: .now))
      let opening = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
      for size in [1, network.batchSize] {
        let inputs = Array(repeating: opening, count: size)
        var times: [Double] = []
        for _ in 0..<100 {
          let begin = ContinuousClock.now
          _ = try await network.evaluate(inputs)
          times.append(begin.duration(to: .now).milliseconds)
        }
        reportTimes("inference-\(size)", times: times)
      }
      let timing = InferenceTiming(network)
      try await InferenceSession.withSession(using: timing, parallelism: 1) { service in
        try await LiveOpponents.shared.withSession(service) {
          try await benchmarkMoves(
            using: service, timing: timing, positions: positions, seeds: seeds)
        }
      }
    }
  }

  private func benchmarkMoves(
    using service: InferenceSession, timing: InferenceTiming, positions: [Position], seeds: [UInt64]
  ) async throws {
    for entrant in entrants {
      var wall = [Double]()
      var cpu = [Double]()
      var samples = [InferenceTiming.Sample]()
      var thermal = [String: Int]()
      for (index, position) in positions.enumerated() {
        let cpuStart = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        let begin = ContinuousClock.now
        let move = try await entrant.move(in: position, seed: seeds[index], network: service)
        wall.append(begin.duration(to: .now).milliseconds)
        cpu.append(Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpuStart) / 1e6)
        samples.append(timing.take())
        thermal[Self.thermalState, default: 0] += 1
        guard let move, position.isLegal(move) else { throw CalibrationError.missingMove }
      }
      reportTimes(entrant.name, times: wall)
      reportTimes("process CPU", times: cpu)
      reportTimes("inference wall", times: samples.map(\.milliseconds))
      reportTimes("inference calls", times: samples.map { Double($0.calls) }, unit: "calls")
      reportTimes("network inputs", times: samples.map { Double($0.positions) }, unit: "positions")
      print("thermal state after decisions", thermal.sorted { $0.key < $1.key })
      let worst = wall.firstIndex(of: wall.max()!)!
      print(
        "slowest position", worst, "cpu ms", cpu[worst], "inference ms",
        samples[worst].milliseconds, "calls", samples[worst].calls,
        "inputs", samples[worst].positions)
    }
  }

  private static var thermalState: String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: "nominal"
    case .fair: "fair"
    case .serious: "serious"
    case .critical: "critical"
    @unknown default: "unknown"
    }
  }

  private func reportTimes(_ name: String, times: [Double], unit: String = "ms") {
    let sorted = times.sorted()
    let mean = times.reduce(0, +) / Double(times.count)
    let median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    let p95 = sorted[(95 * sorted.count - 1) / 100]
    print(
      name, "n", times.count, "mean/median/p95/max", unit,
      String(format: "%.4f %.4f %.4f %.4f", mean, median, p95, sorted.last!))
  }
}
