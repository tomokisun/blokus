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

  static func candidates(at bit: Int, blocked: CellSet) -> [Placement] {
    let cell = Cell(bitIndex: bit)
    let above = Cell(row: cell.row - 1, column: cell.column)
    let left = Cell(row: cell.row, column: cell.column - 1)
    let contact = Contact(
      above: cell.row == 0 || blocked.contains(above),
      left: cell.column == 0 || blocked.contains(left)
    )
    return covering[contact.bucket(for: bit)]
  }

  private static let covering: [[Placement]] = {
    var table = [[Placement]](repeating: [], count: Cell.bitCapacity * 4)
    for piece in Piece.allCases {
      for orientation in piece.orientations {
        let anchors = orientation.cells.flatMap { offset in
          Contact.all.compactMap { contact in
            contact.allows(offset, in: orientation) ? (offset, contact) : nil
          }
        }
        for row in 0...(Cell.boardSize - orientation.height) {
          for column in 0...(Cell.boardSize - orientation.width) {
            let origin = Cell(row: row, column: column)
            let placement = Placement(Move(orientation: orientation, origin: origin))
            for (offset, contact) in anchors {
              let bit = origin.translated(by: offset).bitIndex
              table[contact.bucket(for: bit)].append(placement)
            }
          }
        }
      }
    }
    return table
  }()
}

private struct Contact: Sendable {
  let above: Bool
  let left: Bool

  static let all = [
    Contact(above: true, left: true), Contact(above: true, left: false),
    Contact(above: false, left: true), Contact(above: false, left: false),
  ]

  func bucket(for bit: Int) -> Int { bit * 4 + (above ? 0 : 2) + (left ? 0 : 1) }

  func allows(_ cell: Cell, in orientation: Orientation) -> Bool {
    let vertical = Cell(row: cell.row + (above ? -1 : 1), column: cell.column)
    let horizontal = Cell(row: cell.row, column: cell.column + (left ? -1 : 1))
    return !orientation.cells.contains(vertical) && !orientation.cells.contains(horizontal)
  }
}
