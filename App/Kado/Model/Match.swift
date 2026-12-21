import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct Ply: Identifiable, Equatable, Sendable {
  let id: Int
  let player: Player
  let move: Move
}

struct Finish: Equatable, Codable, Sendable {
  let previousRating: Double?
  let resigned: Bool
  var excludedFromMeasurement: Bool?
}

struct LadderResult {
  fileprivate let scores: Scores?
  fileprivate let table: ComputerTable
  fileprivate let analyses: [MoveAnalysis]

  func record(in profile: inout PlayerProfile) -> Finish {
    if let scores {
      let change = profile.finish(scores, against: table, analyses: analyses)
      return Finish(previousRating: change.previous, resigned: false)
    }
    let previousCount = profile.measuringProgress
    let change = profile.resign(against: table, analyses: analyses)
    return Finish(
      previousRating: change.previous, resigned: true,
      excludedFromMeasurement: profile.isMeasuring && previousCount == profile.measuringProgress)
  }
}

struct Match: Sendable, Identifiable {
  private enum Kind: Sendable {
    case ladder(DecisionHistory)
    case practice(PracticeLevels)
  }

  private var kind: Kind
  let id = UUID()
  let table: ComputerTable
  let seed: UInt64
  let perspective: BoardPerspective
  private(set) var game: Game
  private(set) var board: Position
  private(set) var options: PlayOptions
  private(set) var history: [Ply] = []
  private(set) var finish: Finish?
  private(set) var resignationRequested = false
  private(set) var humanStoppedEarly = false

  var practiceLevels: PracticeLevels? {
    if case .practice(let levels) = kind { return levels }
    return nil
  }

  var isPractice: Bool { practiceLevels != nil }

  var ratingEvidence: DecisionHistory? {
    if case .ladder(let evidence) = kind { return evidence }
    return nil
  }

  var decisions: DecisionHistory { ratingEvidence ?? DecisionHistory(human: human) }

  private mutating func updateEvidence(_ update: (inout DecisionHistory) -> Void) {
    guard case .ladder(var evidence) = kind else { return }
    update(&evidence)
    kind = .ladder(evidence)
  }

  init(table: ComputerTable, seed: UInt64) {
    self.init(table: table, seed: seed, kind: .ladder(DecisionHistory(human: table.human)))
  }

  init(practice levels: PracticeLevels, human: Player, seed: UInt64) {
    self.init(table: levels.table(for: human), seed: seed, kind: .practice(levels))
  }

  private init(table: ComputerTable, seed: UInt64, kind: Kind) {
    self.kind = kind
    self.table = table
    self.seed = seed
    perspective = BoardPerspective(table.human)
    game = Game(human: table.human)
    board = game.position.viewed(from: perspective)
    options = PlayOptions(board, for: table.human)
  }

  var human: Player { table.human }
  var humanState: PlayerState { board[human] }
  var isHumanTurn: Bool { position.turn == human }
  var position: Position { game.position }
  var moveSeed: UInt64 {
    guard let player = position.turn, let level = table[player] else {
      return seed &+ UInt64(history.count)
    }
    return level.decisionSeed(gameSeed: seed, afterPlacements: history.count)
  }
  var isOver: Bool { finish != nil }
  var awaitingSettlement: Bool { !isOver && (position.isFinished || resignationRequested) }
  var skippableExit: String? { humanStoppedEarly && !isOver ? humanExit : nil }
  var humanExit: String? {
    if position[human].inventory.piecesLeft == 0 { return Words.usedAll }
    return humanStoppedEarly ? Words.noMoves : nil
  }

  mutating func play(_ move: Move) throws(RuleViolation) {
    guard !isOver, !resignationRequested, let player = position.turn else { throw .gameOver }
    let before = position
    try game.play(move)
    if !position.isFinished && position[human].isOut { humanStoppedEarly = true }
    board = position.viewed(from: perspective)
    options = PlayOptions(board, for: human)
    if player == human { updateEvidence { $0.remember(move, before: before) } }
    history.append(Ply(id: history.count, player: player, move: perspective.screen(move)))
  }

  mutating func resolveDecision(_ index: Int, result: Result<MoveAnalysis, DecisionFailure>) {
    guard !isOver else { return }
    updateEvidence { $0.resolve(index, result: result) }
  }

  mutating func requestResignation() {
    guard !isOver, !position.isFinished else { return }
    resignationRequested = true
  }

  mutating func completeSettlement(
    _ evidence: DecisionHistory?, record: (LadderResult) -> Finish
  ) {
    guard awaitingSettlement else { return }
    if let evidence { updateEvidence { $0 = evidence } }
    settle(resigning: resignationRequested, record: record)
  }

  mutating func settle(resigning: Bool = false, record: (LadderResult) -> Finish) {
    let scores = position.finalScores
    guard finish == nil, scores != nil || resigning else { return }
    resignationRequested = false
    switch kind {
    case .ladder(let evidence):
      finish = record(LadderResult(scores: scores, table: table, analyses: evidence.completed))
    case .practice:
      finish = Finish(previousRating: nil, resigned: scores == nil)
    }
  }

  func rank(of player: Player) -> Place? {
    if finish?.resigned == true && player == human { return isPractice ? nil : .fourth }
    return position.finalScores?.place(of: player)
  }

  var standings: [Player] {
    if finish?.resigned == true { return isPractice ? [] : [human] }
    return position.finalScores?.standings ?? []
  }

  var resultHeading: String {
    if finish?.resigned == true { return isPractice ? Words.resigned : Words.resignResult }
    guard let scores = position.finalScores else { return Words.results }
    return Words.heading(scores.place(of: human), shared: scores.sharesPlace(human))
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
    guard record.human == human else {
      throw DecodingError.dataCorruptedError(
        forKey: .record, in: fields, debugDescription: "Record and seats disagree")
    }
    for move in record.moves { try play(move) }
    finish = try fields.decodeIfPresent(Finish.self, forKey: .finish)
    if let finish, finish.previousRating.map(PlayerProfile.supportedRatings.contains) != true {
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
      updateEvidence { $0.restore(results, failures: failures, recovered: recovered) }
    }
  }

  func encode(to encoder: any Encoder) throws {
    guard case .ladder(let decisions) = kind else {
      throw EncodingError.invalidValue(
        self, .init(codingPath: encoder.codingPath, debugDescription: "Expected a ladder match"))
    }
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
