package struct Placement: Sendable {
  package let cells: CellSet
  package let orientation: Orientation
  private let originBit: UInt16

  package var catalogueIndex: UInt32 {
    UInt32(orientation.catalogueSlot) << 9 | UInt32(originBit)
  }

  var pieceBit: UInt32 { orientation.piece.bit }

  package var move: Move {
    Move(orientation: orientation, origin: Cell(bitIndex: Int(originBit)))
  }

  init(_ move: Move) {
    originBit = UInt16(move.origin.bitIndex)
    orientation = move.orientation
    cells = move.orientation.cells.reduce(CellSet()) { mask, offset in
      mask | CellSet(move.origin.translated(by: offset))
    }
  }

  private struct Bucket: Sendable {
    var starts = InlineArray<22, UInt16>(repeating: 0)
    var candidates = [Placement]()
  }

  @inline(__always)
  static func visit(
    at bit: Int, blocked: CellSet, inventory: UInt32, until stop: (Placement) -> Bool
  ) -> Bool {
    let cell = Cell(bitIndex: bit)
    let contact = Contact(
      above: cell.row == 0 || blocked.contains(Cell(row: cell.row - 1, column: cell.column)),
      left: cell.column == 0 || blocked.contains(Cell(row: cell.row, column: cell.column - 1))
    )
    let bucket = covering[contact.bucket(for: bit)]
    var pieces = inventory
    while pieces != 0 {
      let piece = pieces.trailingZeroBitCount
      pieces &= pieces &- 1
      let start = Int(bucket.starts[piece])
      let end = Int(bucket.starts[piece + 1])
      for index in start..<end {
        let candidate = bucket.candidates[index]
        if !blocked.intersects(candidate.cells), stop(candidate) { return true }
      }
    }
    return false
  }

  private static let covering: [Bucket] = {
    var table = [Bucket](repeating: Bucket(), count: Cell.bitCapacity * 4)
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
            let move = Move(orientation: orientation, origin: origin)
            let placement = Placement(move)
            for (offset, contact) in anchors {
              let bit = origin.translated(by: offset).bitIndex
              table[contact.bucket(for: bit)].candidates.append(placement)
            }
          }
        }
      }
      for index in table.indices {
        let end = UInt16(table[index].candidates.count)
        table[index].starts[Int(piece.rawValue) + 1] = end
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
