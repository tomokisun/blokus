import KadoRules

struct PlayOptions: Sendable {
  private let moves: [Piece: [Move]]

  init(_ position: Position) {
    moves = Dictionary(grouping: position.legalMoves(for: .blue), by: \.piece)
  }

  subscript(piece: Piece) -> [Move] { moves[piece] ?? [] }

  func contains(_ piece: Piece) -> Bool { moves[piece] != nil }

  func supports(_ orientation: Orientation) -> Bool {
    self[orientation.piece].contains { $0.orientation == orientation }
  }
}
