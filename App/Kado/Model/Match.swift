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
}

struct Match: Sendable {
  let table: ComputerTable
  let seed: UInt64
  private(set) var game = Game()
  private(set) var history: [Ply] = []
  private(set) var finish: Finish?

  init(table: ComputerTable, seed: UInt64) {
    self.table = table
    self.seed = seed
  }

  var position: Position { game.position }
  var moveSeed: UInt64 { seed &+ UInt64(history.count) }
  var isOver: Bool { finish != nil }

  mutating func play(_ move: Move) throws(RuleViolation) {
    guard !isOver, let player = position.turn else { throw .gameOver }
    try game.play(move)
    history.append(Ply(id: history.count, player: player, move: move))
  }

  mutating func settle(profile: inout PlayerProfile, resigning: Bool = false) {
    guard finish == nil else { return }
    let change: RatingChange
    if let scores = position.finalScores {
      change = profile.finish(scores, against: table)
      finish = Finish(previousRating: change.previous, resigned: false)
    } else if resigning {
      change = profile.resign(against: table)
      finish = Finish(previousRating: change.previous, resigned: true)
    }
  }

  func rank(of player: Player) -> Place {
    if let scores = position.finalScores { return scores.place(of: player) }
    if player == .blue { return .fourth }
    let higher = Player.allCases.count {
      $0 != .blue && position[$0].score > position[player].score
    }
    return Place(rawValue: higher + 1)!
  }

  var standings: [Player] {
    Player.allCases.sorted { rank(of: $0).rawValue < rank(of: $1).rawValue }
  }
}

extension Match: Codable {
  private enum CodingKeys: CodingKey { case table, seed, record, finish }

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
    guard position.isFinished == (finish?.resigned == false) else {
      throw DecodingError.dataCorruptedError(
        forKey: .finish, in: fields, debugDescription: "Result and record disagree")
    }
  }

  func encode(to encoder: any Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    try fields.encode(table, forKey: .table)
    try fields.encode(seed, forKey: .seed)
    try fields.encode(game.record, forKey: .record)
    try fields.encodeIfPresent(finish, forKey: .finish)
  }
}
