import KadoRules

package struct PositionFeatures: Sendable {
  package static let planes = 24
  package static let seatWidth = 52
  package static let contextSize = 4 * seatWidth
  package static let area = Cell.boardSize * Cell.boardSize

  package let cells: [UInt32]
  package let context: [Float]

  package init(_ position: Position, perspective: BoardPerspective) {
    var cells = [UInt32](repeating: 0, count: Self.area)
    var context = [Float](repeating: 0, count: Self.contextSize)
    let screen = perspective.screenIndices
    var ranges = InlineArray<4, CellSet>(repeating: CellSet())
    var piecesLeft = 0
    for index in 0..<4 {
      let seat = perspective.seat(index)
      let state = position[seat]
      let inventory = state.inventory
      let forbidden = position.occupied | state.edges
      let corners = state.isOut ? CellSet() : state.openCorners
      let one = (corners | corners.edges) - forbidden
      let two = (one | one.edges) - forbidden
      let three = (two | two.edges) - forbidden
      let four = (three | three.edges) - forbidden
      ranges[index] = four
      func mark(_ mask: CellSet, plane: Int) {
        let value = UInt32(1) << (4 * plane + index)
        mask.forEachBit { cells[screen[$0]] |= value }
      }
      mark(state.cells, plane: 0)
      mark(corners, plane: 1)
      mark(forbidden, plane: 2)
      mark(one, plane: 3)
      mark(two, plane: 4)
      mark(four, plane: 5)

      let offset = index * Self.seatWidth
      let counts = position.placementCounts(for: seat)
      var playable = 0
      for piece in Piece.allCases where inventory.contains(piece) {
        let kind = Int(piece.rawValue)
        context[offset + kind] = 1
        if counts[kind] > 0 {
          playable += piece.size
          context[offset + 21 + kind] = Float(Int.bitWidth - counts[kind].leadingZeroBitCount) / 8
        }
      }
      piecesLeft += inventory.piecesLeft
      context[offset + 42] = Float(21 - inventory.piecesLeft) / 21
      context[offset + 43] = Float(inventory.squaresLeft) / 89
      context[offset + 44] = state.isOut ? 1 : 0
      context[offset + 45] = Float(corners.count) / 16
      context[offset + 46] = Float(one.count) / 50
      context[offset + 47] = Float(two.count) / 100
      context[offset + 48] = Float(four.count) / 200
      context[offset + 49] = Float(playable) / 89
    }
    for index in 0..<4 {
      var exclusive = ranges[index]
      for other in 0..<4 where other != index { exclusive = exclusive - ranges[other] }
      let offset = index * Self.seatWidth
      context[offset + 50] = Float(84 - piecesLeft) / 84
      context[offset + 51] = Float(exclusive.count) / 80
    }
    self.cells = cells
    self.context = context
  }
}

package struct PolicyEncoding: Sendable {
  package static let mapCount = 3
  package static let pieceOffset = mapCount * PositionFeatures.area
  package static let size = pieceOffset + Piece.allCases.count
  package static let padding = UInt16(size)
  package static let maxIndices = 28
  package static let candidates = 32

  let screen: [Int]
  let forbidden: CellSet
  let corners: CellSet

  package init(_ position: Position, for mover: Player) {
    screen = BoardPerspective(mover).screenIndices
    forbidden = position.occupied | position[mover].edges
    corners = position[mover].openCorners
  }

  package func indices(for placement: Placement) -> [UInt16] {
    var result = [UInt16]()
    result.reserveCapacity(Self.maxIndices)
    forEachIndex(of: placement) { result.append(UInt16($0)) }
    return result
  }

  @inline(__always)
  func forEachIndex(of placement: Placement, _ visit: (Int) -> Void) {
    let footprint = placement.footprint
    let cells = footprint.cells
    let edges = footprint.edges - (forbidden | cells)
    let newCorners = footprint.diagonals - (forbidden | corners | cells | edges)
    cells.forEachBit { visit(screen[$0]) }
    edges.forEachBit { visit(400 + screen[$0]) }
    newCorners.forEachBit { visit(800 + screen[$0]) }
    visit(Self.pieceOffset + Int(placement.orientation.piece.rawValue))
  }
}
