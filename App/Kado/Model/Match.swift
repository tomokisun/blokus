import KadoAI
import KadoMatchmaking
import KadoRules

struct Ply: Identifiable, Equatable, Sendable {
  let id: Int
  let player: Player
  let move: Move
}

struct Finish: Equatable, Codable, Sendable {
  let previousRating: Double
  let resigned: Bool
  var excludedFromMeasurement: Bool?
}

struct Match: Sendable {
  let table: ComputerTable
  let seed: UInt64
  private(set) var game = Game()
  private(set) var options = PlayOptions(Position())
  private(set) var history: [Ply] = []
  private(set) var finish: Finish?
  private(set) var resignationRequested = false
  private(set) var blueStoppedEarly = false
  private(set) var decisions = DecisionHistory()

  init(table: ComputerTable, seed: UInt64) {
    self.table = table
    self.seed = seed
  }

  var position: Position { game.position }
  var moveSeed: UInt64 { seed &+ UInt64(history.count) }
  var isOver: Bool { finish != nil }
  var awaitingSettlement: Bool { !isOver && (position.isFinished || resignationRequested) }
  var blueExit: String? {
    if position[.blue].inventory.piecesLeft == 0 { return Words.usedAll }
    return blueStoppedEarly ? Words.noMoves : nil
  }

  mutating func play(_ move: Move) throws(RuleViolation) {
    guard !isOver, !resignationRequested, let player = position.turn else { throw .gameOver }
    let before = position
    try game.play(move)
    if !position.isFinished && position[.blue].isOut { blueStoppedEarly = true }
    options = PlayOptions(position)
    if player == .blue { decisions.remember(move, before: before) }
    history.append(Ply(id: history.count, player: player, move: move))
  }

  mutating func resolveDecision(_ index: Int, result: Result<MoveAnalysis, DecisionFailure>) {
    guard !isOver else { return }
    decisions.resolve(index, result: result)
  }

  mutating func requestResignation() {
    guard !isOver, !position.isFinished else { return }
    resignationRequested = true
  }

  mutating func completeSettlement(_ evidence: DecisionHistory, profile: inout PlayerProfile) {
    guard awaitingSettlement else { return }
    decisions = evidence
    settle(profile: &profile, resigning: resignationRequested)
  }

  mutating func settle(profile: inout PlayerProfile, resigning: Bool = false) {
    guard finish == nil else { return }
    let change: RatingChange
    if let scores = position.finalScores {
      change = profile.finish(scores, against: table, analyses: decisions.completed)
      finish = Finish(previousRating: change.previous, resigned: false)
    } else if resigning {
      resignationRequested = false
      let previousCount = profile.measuringProgress
      change = profile.resign(against: table, analyses: decisions.completed)
      finish = Finish(
        previousRating: change.previous, resigned: true,
        excludedFromMeasurement: profile.isMeasuring && previousCount == profile.measuringProgress)
    }
  }

  func rank(of player: Player) -> Place? {
    if finish?.resigned == true && player == .blue { return .fourth }
    return position.finalScores?.place(of: player)
  }

  var standings: [Player] {
    if finish?.resigned == true { return [.blue] }
    return position.finalScores?.standings ?? []
  }

  var resultHeading: String {
    if finish?.resigned == true { return Words.resignResult }
    guard let scores = position.finalScores else { return Words.results }
    return Words.heading(scores.place(of: .blue), shared: scores.sharesPlace(.blue))
  }
}

extension Match: Codable {
  private enum CodingKeys: CodingKey {
    case table, seed, record, finish, analyses, expired, analyserID, settling
    case analysisFailures, recoveredTimeouts, resignationRequested
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      table: try fields.decode(ComputerTable.self, forKey: .table),
      seed: try fields.decode(UInt64.self, forKey: .seed)
    )
    let record = try fields.decode(GameRecord.self, forKey: .record)
    for move in record.moves { try play(move) }
    finish = try fields.decodeIfPresent(Finish.self, forKey: .finish)
    if let finish, !PlayerProfile.supportedRatings.contains(finish.previousRating) {
      throw DecodingError.dataCorruptedError(
        forKey: .finish, in: fields, debugDescription: "Previous rating outside the supported range"
      )
    }
    let settling = try fields.decodeIfPresent(Bool.self, forKey: .settling) ?? false
    resignationRequested =
      try fields.decodeIfPresent(Bool.self, forKey: .resignationRequested) ?? false
    guard !resignationRequested || (finish == nil && !position.isFinished),
      !settling || finish == nil, position.isFinished == (settling || finish?.resigned == false)
    else {
      throw DecodingError.dataCorruptedError(
        forKey: .finish, in: fields, debugDescription: "Result and record disagree")
    }
    if (try? fields.decode(String.self, forKey: .analyserID)) == GamePerformance.analyserID {
      let results = (try? fields.decode([MoveAnalysis].self, forKey: .analyses)) ?? []
      let legacy = (try? fields.decode(Set<Int>.self, forKey: .expired)) ?? []
      var failures =
        (try? fields.decode([Int: DecisionFailure].self, forKey: .analysisFailures)) ?? [:]
      for index in legacy where failures[index] == nil { failures[index] = .legacyUnknown }
      let recovered = (try? fields.decode(Set<Int>.self, forKey: .recoveredTimeouts)) ?? []
      decisions.restore(results, failures: failures, recovered: recovered)
    }
  }

  func encode(to encoder: any Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    try fields.encode(table, forKey: .table)
    try fields.encode(seed, forKey: .seed)
    try fields.encode(game.record, forKey: .record)
    try fields.encodeIfPresent(finish, forKey: .finish)
    if resignationRequested { try fields.encode(true, forKey: .resignationRequested) }
    if position.isFinished && finish == nil { try fields.encode(true, forKey: .settling) }
    try fields.encode(GamePerformance.analyserID, forKey: .analyserID)
    try fields.encode(decisions.completed, forKey: .analyses)
    try fields.encode(decisions.failures, forKey: .analysisFailures)
    try fields.encode(decisions.recoveredTimeouts.sorted(), forKey: .recoveredTimeouts)
  }
}
