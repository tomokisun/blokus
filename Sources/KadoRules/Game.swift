public struct GameRecord: Equatable, Codable, Sendable {
  public enum Setup: String, Codable, Sendable {
    case fourCorners
  }

  public let setup: Setup
  public fileprivate(set) var moves: [Move]

  public init(moves: [Move] = []) {
    setup = .fourCorners
    self.moves = moves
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

  public init() {
    position = Position()
    record = GameRecord()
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
