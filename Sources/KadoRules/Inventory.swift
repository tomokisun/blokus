public struct Inventory: Equatable, Sendable {
  private(set) var bits: UInt32 = (1 << Piece.allCases.count) - 1
  public private(set) var squaresLeft = 89
  public private(set) var lastPiece: Piece?

  public var piecesLeft: Int { bits.nonzeroBitCount }
  public var remaining: [Piece] { Piece.allCases.filter(contains) }

  public func contains(_ piece: Piece) -> Bool {
    bits & piece.bit != 0
  }

  public var score: Int {
    guard bits == 0 else { return -squaresLeft }
    return lastPiece == .monomino ? 20 : 15
  }

  mutating func use(_ piece: Piece) {
    precondition(contains(piece))
    bits &= ~piece.bit
    squaresLeft -= piece.size
    lastPiece = piece
  }
}

extension Piece {
  var bit: UInt32 { 1 << rawValue }
}
