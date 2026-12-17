package struct Placement: Sendable {
  package let cells: CellSet
  package let orientation: Orientation
  let pieceBit: UInt32
  private let originBit: UInt16

  package var move: Move {
    Move(orientation: orientation, origin: Cell(bitIndex: Int(originBit)))
  }

  init(_ move: Move) {
    originBit = UInt16(move.origin.bitIndex)
    orientation = move.orientation
    pieceBit = move.piece.bit
    cells = move.orientation.cells.reduce(CellSet()) { mask, offset in
      mask | CellSet(move.origin.translated(by: offset))
    }
  }

  static let covering: [[Placement]] = {
    var table = [[Placement]](repeating: [], count: Cell.bitCapacity)
    for piece in Piece.allCases {
      for orientation in piece.orientations {
        for row in 0...(Cell.boardSize - orientation.height) {
          for column in 0...(Cell.boardSize - orientation.width) {
            let origin = Cell(row: row, column: column)
            let placement = Placement(Move(orientation: orientation, origin: origin))
            for cell in placement.cells {
              table[cell.bitIndex].append(placement)
            }
          }
        }
      }
    }
    return table
  }()
}
