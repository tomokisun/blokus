import KadoRules

private struct Reach {
  let corners: CellSet
  let one: CellSet
  let two: CellSet
  let three: CellSet
  let four: CellSet

  init(corners: CellSet, blocked: CellSet) {
    self.corners = corners
    one = (corners | corners.edges) - blocked
    two = (one | one.edges) - blocked
    three = (two | two.edges) - blocked
    four = (three | three.edges) - blocked
  }
}

private struct Rival {
  let blocked: CellSet
  let reach: Reach

  init(_ state: PlayerState, occupied: CellSet) {
    blocked = occupied | state.edges
    reach = Reach(corners: state.openCorners, blocked: blocked)
  }

  func loss(covering cells: CellSet) -> Double {
    guard cells.intersects(reach.four) else { return 0 }
    let next = Reach(corners: reach.corners - cells, blocked: blocked | cells)
    return 0.22 * Double(reach.corners.count - next.corners.count)
      + 0.22 * Double(reach.one.count - next.one.count)
      + 0.14 * Double(reach.four.count - next.four.count)
  }
}

struct Territory {
  private let corners: CellSet
  private let blocked: CellSet
  private var rivals: [Rival] = []
  private var edges = CellSet()
  private var immediate = CellSet()
  private var contested = CellSet()
  private var distant = CellSet()

  init(_ position: Position, for player: Player) {
    corners = position[player].openCorners
    blocked = position.occupied | position[player].edges
    for other in Player.allCases where other != player && !position[other].isOut {
      let rival = Rival(position[other], occupied: position.occupied)
      rivals.append(rival)
      edges = edges | position[other].edges
      immediate = immediate | rival.reach.one
      contested = contested | rival.reach.two
      distant = distant | rival.reach.four
    }
  }

  func value(of placement: Placement) -> Double {
    let footprint = placement.footprint
    let cells = footprint.cells
    let unavailable = blocked | cells | footprint.edges
    let next = Reach(corners: (corners | footprint.diagonals) - unavailable, blocked: unavailable)
    let piece = placement.orientation.piece
    let space =
      0.30 * Double(next.one.count) + 0.24 * Double(next.two.count)
      + 0.15 * Double(next.three.count) + 0.37 * Double(next.four.count)
      - 0.35 * Double(next.corners.count)
    let exposure =
      0.32 * Double((next.corners & contested).count)
      + 0.43 * Double((next.two & contested).count) + 0.18 * Double((next.four & distant).count)
    let access =
      0.24 * Double((next.three & edges).count)
      + 0.28 * Double((next.four & immediate).count)
    let invasion =
      0.94 * Double((cells & distant).count) - 0.25 * Double((cells & contested).count)
      + 0.45 * Double((cells & edges).count)
    let denial = rivals.reduce(0.0) { $0 + $1.loss(covering: cells) }
    return 2.65 * Double(piece.size) + piece.urgency + space - exposure + access + invasion + denial
  }
}

extension Piece {
  fileprivate var urgency: Double {
    switch self {
    case .x5, .w5, .f5, .z5, .o4, .v5, .t5: 1.40
    case .i5, .u5, .i4, .z4: 0.65
    case .monomino: -2.15
    default: 0
    }
  }
}
