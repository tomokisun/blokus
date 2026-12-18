package struct Placement: Sendable {
  package struct Footprint: Sendable {
    package let cells: CellSet
    package let edges: CellSet
    package let diagonals: CellSet

    init(_ move: Move) {
      let mask = move.orientation.cells.reduce(CellSet()) { mask, offset in
        mask | CellSet(move.origin.translated(by: offset))
      }
      cells = mask
      edges = mask.edges
      diagonals = mask.diagonals
    }
  }

  package let orientation: Orientation
  private let originBit: UInt16
  package let catalogueIndex: UInt16

  package var footprint: Footprint { Self.catalogue.footprints[Int(catalogueIndex)] }
  package var cells: CellSet { footprint.cells }
  var pieceBit: UInt32 { orientation.piece.bit }

  package var move: Move {
    Move(orientation: orientation, origin: Cell(bitIndex: Int(originBit)))
  }

  private init(_ move: Move, index: UInt16) {
    originBit = UInt16(move.origin.bitIndex)
    orientation = move.orientation
    catalogueIndex = index
  }

  init(_ move: Move) {
    self.init(move, index: Self.catalogue.indices[Self.slot(move)])
  }

  private static func slot(_ move: Move) -> Int {
    move.orientation.catalogueSlot * Cell.bitCapacity + move.origin.bitIndex
  }

  private struct Candidate: Sendable {
    let first: UInt64
    let second: UInt64
    let third: UInt64
    let placement: Placement
    let lane: UInt8

    init(_ placement: Placement, bits: SIMD8<UInt64>, row: Int) {
      let start = min(row / 3, 4)
      first = bits[start]
      second = bits[start + 1]
      third = bits[start + 2]
      self.placement = placement
      lane = UInt8(start)
    }

    @inline(__always)
    func fits(_ blocked: SIMD8<UInt64>) -> Bool {
      let offset = Int(lane)
      return (first & blocked[offset] | second & blocked[offset + 1] | third & blocked[offset + 2]) == 0
    }
  }

  private struct Bucket: Sendable {
    var starts = InlineArray<22, UInt16>(repeating: 0)
    var candidates = [Candidate]()
  }

  private struct Catalogue: Sendable {
    var indices = [UInt16](repeating: .max, count: 21 * 8 * Cell.bitCapacity)
    var footprints = [Footprint]()
    var covering = [Bucket](repeating: Bucket(), count: Cell.bitCapacity * 4)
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
    let bucket = catalogue.covering[contact.bucket(for: bit)]
    var pieces = inventory
    while pieces != 0 {
      let piece = pieces.trailingZeroBitCount
      pieces &= pieces &- 1
      let start = Int(bucket.starts[piece])
      let end = Int(bucket.starts[piece + 1])
      for index in start..<end {
        let candidate = bucket.candidates[index]
        if candidate.fits(blocked.bits), stop(candidate.placement) { return true }
      }
    }
    return false
  }

  private static let catalogue: Catalogue = {
    var table = Catalogue()
    table.footprints.reserveCapacity(32_000)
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
            let id = UInt16(table.footprints.count)
            let placement = Placement(move, index: id)
            let footprint = Footprint(move)
            table.footprints.append(footprint)
            table.indices[slot(move)] = id
            let candidate = Candidate(placement, bits: footprint.cells.bits, row: row)
            for (offset, contact) in anchors {
              let bit = origin.translated(by: offset).bitIndex
              table.covering[contact.bucket(for: bit)].candidates.append(candidate)
            }
          }
        }
      }
      for index in table.covering.indices {
        let end = UInt16(table.covering[index].candidates.count)
        table.covering[index].starts[Int(piece.rawValue) + 1] = end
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
