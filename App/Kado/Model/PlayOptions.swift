import KadoRules

struct PlayOptions: Sendable {
  private let moves: [Piece: [Move]]
  enum Fit { case ready, turn, reflect, cannotStart, unavailable }
  private let opening: Bool

  init(_ position: Position, for human: Player = .blue) {
    opening = position[human].cells.isEmpty
    moves = Dictionary(grouping: position.legalMoves(for: human), by: \.piece)
  }

  subscript(piece: Piece) -> [Move] { moves[piece] ?? [] }

  func contains(_ piece: Piece) -> Bool { moves[piece] != nil }

  func fit(of facing: Orientation) -> Fit {
    guard contains(facing.piece) else { return opening ? .cannotStart : .unavailable }
    if supports(facing) { return .ready }
    var rotated = facing
    for _ in 0..<3 {
      rotated = rotated.rotatedClockwise()
      if supports(rotated) { return .turn }
    }
    return .reflect
  }

  private func supports(_ orientation: Orientation) -> Bool {
    self[orientation.piece].contains { $0.orientation == orientation }
  }
}
