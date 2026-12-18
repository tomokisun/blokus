import KadoRules

package struct BoardPerspective: Sendable {
  package let mover: Player

  package init(_ mover: Player) {
    self.mover = mover
  }

  package func seat(_ offset: Int) -> Player {
    Player(rawValue: (mover.rawValue + offset) % 4)!
  }

  package func index(of cell: Cell) -> Int {
    let row = cell.row
    let column = cell.column
    switch mover {
    case .blue: return row * 20 + column
    case .yellow: return (19 - column) * 20 + row
    case .red: return (19 - row) * 20 + 19 - column
    case .green: return column * 20 + 19 - row
    }
  }
}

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
    var ranges = [CellSet]()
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
      ranges.append(four)
      let masks = [state.cells, corners, forbidden, one, two, four]
      for (plane, mask) in masks.enumerated() {
        let bit = UInt32(1) << (4 * plane + index)
        for cell in mask { cells[perspective.index(of: cell)] |= bit }
      }

      let offset = index * Self.seatWidth
      var counts = [Int](repeating: 0, count: Piece.allCases.count)
      for move in position.legalMoves(for: seat) {
        counts[Int(move.piece.rawValue)] += 1
      }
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

  let perspective: BoardPerspective
  let forbidden: CellSet
  let corners: CellSet

  package init(_ position: Position, for mover: Player) {
    perspective = BoardPerspective(mover)
    forbidden = position.occupied | position[mover].edges
    corners = position[mover].openCorners
  }

  package func indices(for placement: Placement) -> [UInt16] {
    let cells = placement.cells
    let edges = cells.edges - (forbidden | cells)
    let newCorners = cells.diagonals - (forbidden | corners | cells | edges)
    var result = [UInt16]()
    result.reserveCapacity(Self.maxIndices)
    for cell in cells { result.append(UInt16(perspective.index(of: cell))) }
    for cell in edges { result.append(UInt16(400 + perspective.index(of: cell))) }
    for cell in newCorners { result.append(UInt16(800 + perspective.index(of: cell))) }
    result.append(UInt16(Self.pieceOffset + Int(placement.orientation.piece.rawValue)))
    return result
  }
}
