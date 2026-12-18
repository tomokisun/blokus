public struct GameRecord: Equatable, Codable, Sendable {
  public enum Setup: String, Codable, Sendable {
    case fourCorners
  }

  public let setup: Setup
  public let human: Player
  public fileprivate(set) var moves: [Move]

  public init(moves: [Move] = [], human: Player = .blue) {
    self.human = human
    setup = .fourCorners
    self.moves = moves
  }

  public init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    setup = try fields.decode(Setup.self, forKey: .setup)
    human = try fields.decodeIfPresent(Player.self, forKey: .human) ?? .blue
    moves = try fields.decode([Move].self, forKey: .moves)
  }

  public func replay() throws(RuleViolation) -> Position {
    var position = Position()
    for move in moves { try position.play(move) }
    return position
  }
}

public struct Game: Equatable, Sendable {
  public private(set) var position: Position
  public private(set) var record: GameRecord

  public init(human: Player = .blue) {
    position = Position()
    record = GameRecord(human: human)
  }

  public init(record: GameRecord) throws(RuleViolation) {
    position = try record.replay()
    self.record = record
  }

  public mutating func play(_ move: Move) throws(RuleViolation) {
    try position.play(move)
    record.moves.append(move)
  }
}
