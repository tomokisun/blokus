import Foundation
import KadoAI
import KadoMatchmaking
import KadoNeural
import KadoRules

struct TableTrial {
  static let usage =
    "KadoCalibration table <normal|relief|welcome> <level> <games> <seed> [<rival> <other> <other>]"

  let mode: TableMode
  let fixture: Fixture
  let games: Int
  let seed: UInt64

  init(_ arguments: [String]) throws {
    guard [4, 7].contains(arguments.count), let mode = TableMode(rawValue: arguments[0]),
      let proxy = Int(arguments[1]).flatMap(Level.init(rawValue:)),
      let games = Int(arguments[2]), (1...100_000).contains(games),
      mode == .welcome || games.isMultiple(of: Player.allCases.count),
      let seed = UInt64(arguments[3])
    else { throw CalibrationError.invalidArguments }

    let table: ComputerTable
    if arguments.count == 7 {
      let roles = arguments.dropFirst(4).compactMap { Int($0).flatMap(Level.init(rawValue:)) }
      guard roles.count == 3, roles[0] >= max(roles[1], roles[2]) else {
        throw CalibrationError.invalidArguments
      }
      table = ComputerTable(firstOther: roles[1], rival: roles[0], secondOther: roles[2])
    } else {
      let scale = LevelScale(ratings: Level.allCases.map(\.elo))!
      let rating = Double(proxy.elo)
      table = scale.table(at: rating, offsets: mode.offsets(at: rating))
    }
    self.mode = mode
    self.fixture = Fixture(proxy: proxy, table: table)
    self.games = games
    self.seed = seed
  }

  struct Result: Encodable {
    let seat: Player
    let rival: Player
    let scores: Scores
    let seed: UInt64
  }

  struct Sample: Encodable {
    let mode: TableMode
    let proxy: Level
    let opponents: [Level]
    let seed: UInt64
    let results: [Result]
  }

  func run() async throws {
    let workers = SkillWorkers.limit
    let table = fixture.table
    let levels = [table.rival, table.firstOther, table.secondOther]
    var random = RandomStream(seed: seed)
    let seats = TableTuner.seating(mode, games: games, seed: random.next())
    let matches = seats.map { seat in
      let seated = Fixture(proxy: fixture.proxy, table: table.assigning(seat))
      return Match(levels: seated.levels, seed: random.next())
    }
    let scores = try await Opponent.$offlineSkillCalibration.withValue(true) {
      if max(fixture.proxy, table.rival) <= .strongestSearch {
        return try await SelfPlay.play(matches, workers: workers)
      }
      let model = try await KadoNetwork.prewarm(cpuOnly: false, parallelism: workers)
      return try await model.withOpponents(parallelism: workers) {
        try await SelfPlay.play(matches, workers: workers)
      }
    }
    let results = matches.indices.map { index in
      Result(
        seat: seats[index].human, rival: seats[index].rival,
        scores: scores[index], seed: matches[index].seed)
    }
    let sample = Sample(
      mode: mode, proxy: fixture.proxy, opponents: levels, seed: seed, results: results)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    var data = try encoder.encode(sample)
    data.append(10)
    try FileHandle.standardOutput.write(contentsOf: data)
  }
}
