import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct Fixture: Hashable {
  let proxy: Level
  let table: ComputerTable

  var levels: Seats<Level> {
    Seats(
      blue: table[.blue] ?? proxy, yellow: table[.yellow] ?? proxy, red: table[.red] ?? proxy,
      green: table[.green] ?? proxy)
  }
}

struct Placements {
  private(set) var games = 0
  private var wins = 0
  private var topTwo = 0
  private var againstRival = 0.0

  mutating func record(_ scores: Scores, seating: Seating = Seating(human: .blue)) {
    games += 1
    let place = scores.place(of: seating.human)
    if place == .first { wins += 1 }
    if place == .first || place == .second { topTwo += 1 }
    againstRival += scores.pairwisePoints(for: seating.human, against: seating.rival)
  }

  mutating func combine(_ other: Self) {
    games += other.games
    wins += other.wins
    topTwo += other.topTwo
    againstRival += other.againstRival
  }

  var firstRate: Double { Double(wins) / Double(games) }
  var topTwoRate: Double { Double(topTwo) / Double(games) }
  var rivalRate: Double { againstRival / Double(games) }

  var percentages: String {
    String(
      format: "first %.2f%% top-two %.2f%% vs rival %.2f%%", firstRate * 100,
      topTwoRate * 100, rivalRate * 100)
  }

  func loss(for mode: TableMode) -> Double {
    func square(_ x: Double) -> Double { x * x }
    switch mode {
    case .normal:
      return 1.5 * square(firstRate - 0.30) + square(topTwoRate - 0.60)
        + 0.75 * square(rivalRate - 0.40)
    case .relief: return square(firstRate - 0.40)
    case .welcome: return square(firstRate - 0.60)
    }
  }
}

struct TableResults {
  private(set) var aggregate = Placements()
  private(set) var bySeat = Seats(
    blue: Placements(), yellow: Placements(), red: Placements(), green: Placements())

  mutating func record(_ scores: Scores, seating: Seating) {
    aggregate.record(scores, seating: seating)
    bySeat[seating.human].record(scores, seating: seating)
  }

  mutating func combine(_ other: Self) {
    aggregate.combine(other.aggregate)
    for player in Player.allCases {
      bySeat[player].combine(other.bySeat[player])
    }
  }

  func report(_ label: String) {
    for player in Player.allCases where bySeat[player].games > 0 {
      print(label, player, "games", bySeat[player].games, bySeat[player].percentages)
    }
    print(label, "all games", aggregate.games, aggregate.percentages)
  }
}

struct TableTuner {
  static let proxies =
    [PlayerProfile.startingLevel] + [7, 10, 13, 16, 18].compactMap(Level.init(rawValue:))

  let scale: LevelScale
  let workers: Int

  struct Candidate {
    let offsets: TableOffsets
    let fixtures: [Fixture]
  }

  func candidate(_ offsets: TableOffsets) -> Candidate {
    let fixtures = Self.proxies.map { proxy in
      Fixture(proxy: proxy, table: scale.table(at: Double(scale[proxy]), offsets: offsets))
    }
    return Candidate(offsets: offsets, fixtures: fixtures)
  }

  private func grid(_ mode: TableMode) -> [Candidate] {
    let rivalRange: ClosedRange<Int>
    let otherRange: ClosedRange<Int>
    switch mode {
    case .normal:
      rivalRange = 50...120
      otherRange = -220...0
    case .relief:
      rivalRange = -80...30
      otherRange = -280 ... -50
    case .welcome:
      rivalRange = -170 ... -50
      otherRange = -270 ... -100
    }
    var results: [Candidate] = []
    var seen = Set<[Fixture]>()
    for rival in stride(from: rivalRange.lowerBound, through: rivalRange.upperBound, by: 10) {
      let others = stride(from: otherRange.lowerBound, through: otherRange.upperBound, by: 10)
      for firstOther in others where firstOther < rival {
        for secondOther in others where secondOther < rival {
          if secondOther > firstOther { continue }
          let item = candidate(
            TableOffsets(rival: rival, firstOther: firstOther, secondOther: secondOther))
          if seen.insert(item.fixtures).inserted { results.append(item) }
        }
      }
    }
    return results
  }

  static func seating(_ mode: TableMode, games: Int, seed: UInt64) -> [Seating] {
    var random = RandomStream(seed: seed)
    if mode == .welcome {
      return (0..<games).map { _ in SeatCycle(using: &random).next }
    }
    var cycle = SeatCycle(after: .blue, using: &random)
    return (0..<games).map { _ in cycle.deal(using: &random) }
  }

  private func evaluate(_ input: [Fixture], mode: TableMode, games: Int, seed: UInt64)
    async throws
    -> [Fixture: TableResults]
  {
    var seen = Set<Fixture>()
    let fixtures = input.filter { seen.insert($0).inserted }
    var stream = RandomStream(seed: seed)
    let schedule = Self.seating(mode, games: games, seed: stream.next())
    var matches: [Match] = []
    matches.reserveCapacity(fixtures.count * games)
    for fixture in fixtures {
      for seating in schedule {
        let seated = Fixture(proxy: fixture.proxy, table: fixture.table.assigning(seating))
        matches.append(Match(levels: seated.levels, seed: stream.next()))
      }
    }
    let scores = try await Opponent.$offlineSkillCalibration.withValue(true) {
      try await SelfPlay.play(matches, workers: workers)
    }
    var results = [Fixture: TableResults]()
    for (index, fixture) in fixtures.enumerated() {
      var outcome = TableResults()
      for (score, seating) in zip(scores[(index * games)..<((index + 1) * games)], schedule) {
        outcome.record(score, seating: seating)
      }
      results[fixture] = outcome
    }
    return results
  }

  private func shortlist(
    _ candidates: [Candidate], mode: TableMode, counts: [Fixture: TableResults], limit: Int
  ) -> [Candidate] {
    let evaluated = candidates.map { candidate -> (Candidate, Double) in
      var aggregate = Placements()
      var localLoss = 0.0
      for fixture in candidate.fixtures {
        let outcome = counts[fixture]!.aggregate
        aggregate.combine(outcome)
        localLoss += outcome.loss(for: mode)
      }
      let average = localLoss / Double(candidate.fixtures.count)
      let firstGame =
        mode == .welcome ? counts[candidate.fixtures[0]]!.aggregate.loss(for: mode) : 0
      return (candidate, aggregate.loss(for: mode) + 0.12 * average + 0.45 * firstGame)
    }
    return evaluated.sorted { $0.1 < $1.1 }.prefix(limit).map(\.0)
  }

  private func welcomeCandidates(_ candidates: [Candidate], seed: UInt64) async throws
    -> [Candidate]
  {
    let openingTables = candidates.map {
      Candidate(offsets: $0.offsets, fixtures: [$0.fixtures[0]])
    }
    let games = 16_384
    let records = try await evaluate(
      openingTables.flatMap(\.fixtures), mode: .welcome, games: games, seed: seed)
    let bestLoss = records.values.map { $0.aggregate.loss(for: .welcome) }.min()!
    let tolerance = sqrt(bestLoss) + 0.5 / sqrt(Double(games))
    print("welcome opening games", records.count * games)
    return candidates.filter {
      abs(records[$0.fixtures[0]]!.aggregate.firstRate - 0.60) <= tolerance
    }
  }

  func neighborhood(of offsets: TableOffsets) -> [Candidate] {
    let adjustments = [0, -5, 5, -10, 10]
    var seen = Set<[Fixture]>()
    var candidates: [Candidate] = []
    for rival in adjustments.map({ offsets.rival + $0 }) where rival >= 50 {
      for firstOther in adjustments.map({ offsets.firstOther + $0 }) where firstOther <= 0 {
        for secondOther in adjustments.map({ offsets.secondOther + $0 }) where secondOther <= 0 {
          let entry = candidate(
            TableOffsets(rival: rival, firstOther: firstOther, secondOther: secondOther))
          if seen.insert(entry.fixtures).inserted { candidates.append(entry) }
        }
      }
    }
    return candidates
  }

  func tune(_ mode: TableMode, seed: UInt64) async throws -> TableOffsets {
    var random = RandomStream(seed: seed)
    let start = ContinuousClock.now
    var candidates = grid(mode)
    if mode == .welcome {
      candidates = try await welcomeCandidates(candidates, seed: random.next())
    }
    let pilotGames = 160
    let refinementGames = 1536
    let coarse = try await evaluate(
      candidates.flatMap(\.fixtures), mode: mode, games: pilotGames, seed: random.next())
    print(mode.rawValue, "pilot fixtures", coarse.count, "games", coarse.count * pilotGames)
    let finalists = shortlist(candidates, mode: mode, counts: coarse, limit: 48)
    let refined = try await evaluate(
      finalists.flatMap(\.fixtures), mode: mode, games: refinementGames, seed: random.next())
    var winner = shortlist(finalists, mode: mode, counts: refined, limit: 1)[0]
    var total = coarse.count * pilotGames + refined.count * refinementGames
    if mode == .normal {
      let nearby = neighborhood(of: winner.offsets)
      let games = 3072
      let results = try await evaluate(
        nearby.flatMap(\.fixtures), mode: mode, games: games, seed: random.next())
      winner = shortlist(nearby, mode: mode, counts: results, limit: 1)[0]
      total += results.count * games
    }
    print(
      mode.rawValue, "tuning games", total,
      "elapsed", start.duration(to: .now), "offsets", winner.offsets)
    return winner.offsets
  }

  @discardableResult
  func validate(_ mode: TableMode, offsets: TableOffsets, games: Int, seed: UInt64) async throws
    -> Placements
  {
    let results = try await sample(
      candidate(offsets).fixtures, mode: mode, games: games, seed: seed)
    results.report("\(mode.rawValue) held-out")
    return results.aggregate
  }

  struct NormalCandidate {
    let offsets: TableOffsets
    let anchored: [Fixture]
    let estimated: [Fixture]
  }

  func normalCandidate(_ offsets: TableOffsets) -> NormalCandidate {
    let proxies = Level.allCases.filter { (3...18).contains($0.rawValue) }
    let bands = [0, -60, -30, 30, 60].map { delta in
      proxies.map { level in
        let estimate = Double(scale[level] + delta)
        return Fixture(proxy: level, table: scale.table(at: estimate, offsets: offsets))
      }
    }
    return NormalCandidate(offsets: offsets, anchored: bands[0], estimated: bands.flatMap { $0 })
  }

  func refineNormal(games: Int, seed: UInt64) async throws -> TableOffsets {
    var candidates = [NormalCandidate]()
    for rival in stride(from: 50, through: 95, by: 5) {
      for first in [-25, -29, -30, -31, -35, -45, -55, -70] {
        for second in stride(from: -240, through: -150, by: 10) {
          candidates.append(
            normalCandidate(TableOffsets(rival: rival, firstOther: first, secondOther: second)))
        }
      }
    }
    var seen = Set<Fixture>()
    let fixtures = candidates.flatMap(\.estimated).filter { seen.insert($0).inserted }
    print("normal refinement", candidates.count, "candidates", fixtures.count * games, "games")
    var stream = RandomStream(seed: seed)
    var counts = [Fixture: TableResults]()
    for level in Set(fixtures.map(\.proxy)).sorted() {
      let group = fixtures.filter { $0.proxy == level }
      let results = try await evaluate(group, mode: .normal, games: games, seed: stream.next())
      counts.merge(results) { original, _ in original }
      print("through level", level.rawValue, "fixtures", counts.count)
    }
    func total(_ fixtures: [Fixture]) -> Placements {
      fixtures.reduce(into: Placements()) { total, fixture in
        total.combine(counts[fixture]!.aggregate)
      }
    }
    let ranked = candidates.map { candidate in
      let exact = total(candidate.anchored)
      let estimated = total(candidate.estimated)
      return (
        candidate.offsets, exact.loss(for: .normal) + estimated.loss(for: .normal), exact, estimated
      )
    }
    guard let best = ranked.min(by: { $0.1 < $1.1 }) else {
      throw CalibrationError.insufficientResults
    }
    for (offsets, loss, exact, estimated) in ranked
    where offsets == best.0 || offsets == TableMode.normal.offsets {
      print(offsets, "loss", loss, "fixed", exact.percentages, "estimated", estimated.percentages)
    }
    return best.0
  }

  func screenCeiling(games: Int, seed: UInt64) async throws {
    var random = RandomStream(seed: seed)
    for first in Level.allCases.suffix(3).reversed() {
      for second in Level.allCases.suffix(4).reversed() where second <= first {
        let table = ComputerTable(firstOther: first, rival: .strongest, secondOther: second)
        let fixture = Fixture(proxy: .strongest, table: table)
        let result = try await sample([fixture], mode: .normal, games: games, seed: random.next())
        print(
          "ceiling", first.rawValue, second.rawValue, "normal loss",
          result.aggregate.loss(for: .normal),
          "relief loss", result.aggregate.loss(for: .relief))
      }
    }
  }

  func validateLadder(
    games: Int, seed: UInt64, levels: [Level] = Level.allCases,
    modes: [TableMode] = TableMode.allCases
  ) async throws {
    var random = RandomStream(seed: seed)
    for mode in modes {
      var total = TableResults()
      for level in levels {
        let rating = Double(scale[level])
        let fixture = Fixture(
          proxy: level, table: scale.table(at: rating, offsets: mode.offsets(at: rating)))
        let result = try await sample([fixture], mode: mode, games: games, seed: random.next())
        total.combine(result)
      }
      total.report(mode.rawValue + " ladder")
    }
  }

  private func sample(_ fixtures: [Fixture], mode: TableMode, games: Int, seed: UInt64) async throws
    -> TableResults
  {
    let validation = try await evaluate(fixtures, mode: mode, games: games, seed: seed)
    var aggregate = TableResults()
    for fixture in fixtures {
      let outcome = validation[fixture]!
      aggregate.combine(outcome)
      let levels = [fixture.table.rival, fixture.table.firstOther, fixture.table.secondOther].map(
        \.rawValue)
      let label = "\(mode.rawValue) level \(fixture.proxy.rawValue) opponents \(levels)"
      outcome.report(label)
    }
    return aggregate
  }
}
