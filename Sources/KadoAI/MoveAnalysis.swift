import KadoRules

public struct MoveAnalysis: Equatable, Codable, Sendable {
  public enum Phase: String, Codable, Sendable {
    case opening, middle, endgame
  }

  public let player: Player
  public let move: Move
  public let piecesPlaced: Int
  public let legalMoveCount: Int
  public let rankPercentile: Double
  public let normalizedLoss: Double
  public let isForced: Bool

  public var phase: Phase {
    switch piecesPlaced {
    case ..<4: .opening
    case ..<8: .middle
    default: .endgame
    }
  }

  @concurrent
  public static func analyze(_ move: Move, in position: Position) async throws -> Self {
    try Task.checkCancellation()
    guard let player = position.turn else { throw RuleViolation.gameOver }
    var validation = position
    try validation.play(move)
    let field = Evaluation(position, for: player)
    let placements = position.placements()
    var values = [Double]()
    values.reserveCapacity(placements.count)
    var chosen = 0
    for (index, placement) in placements.enumerated() {
      if index.isMultiple(of: 64) { try Task.checkCancellation() }
      if placement.move == move { chosen = index }
      values.append(field.value(of: placement, skill: 1))
    }
    try Task.checkCancellation()
    return Self(
      player: player, move: move,
      piecesPlaced: Piece.allCases.count - position[player].inventory.piecesLeft,
      values: values, chosen: chosen)
  }

  init(player: Player, move: Move, piecesPlaced: Int, values: [Double], chosen: Int) {
    self.player = player
    self.move = move
    self.piecesPlaced = piecesPlaced
    legalMoveCount = values.count
    let score = values[chosen]
    let best = values.max()!
    let count = Double(values.count)
    let mean = values.reduce(0, +) / count
    let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / count
    let spread = variance.squareRoot()
    isForced = values.count <= 3 || spread < 0.1
    let better = values.count { $0 > score + 1e-9 }
    rankPercentile = 1 - Double(better) / max(1, count - 1)
    normalizedLoss = spread < 0.1 ? 0 : (best - score) / spread
  }
}
