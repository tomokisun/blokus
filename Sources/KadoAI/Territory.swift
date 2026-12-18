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
  let corners: CellSet
  let four: CellSet
  let nearCount: Int
  let farCount: Int

  init(_ reach: Reach, blocked: CellSet) {
    self.blocked = blocked
    corners = reach.corners
    four = reach.four
    nearCount = reach.one.count
    farCount = reach.four.count
  }

  func loss(covering cells: CellSet) -> Double {
    guard cells.intersects(four) else { return 0 }
    let next = Reach(corners: corners - cells, blocked: blocked | cells)
    return 0.22 * Double((corners & cells).count)
      + 0.22 * Double(nearCount - next.one.count)
      + 0.14 * Double(farCount - next.four.count)
  }
}

struct Territory {
  private let corners: CellSet
  private let blocked: CellSet
  private var rivals = InlineArray<3, Rival?>(repeating: nil)
  private var count = 0
  private var edges = CellSet()
  private var immediate = CellSet()
  private var contested = CellSet()
  private var distant = CellSet()

  init(_ position: Position, for player: Player) {
    corners = position[player].openCorners
    blocked = position.occupied | position[player].edges
    for other in Player.allCases where other != player && !position[other].isOut {
      let forbidden = position.occupied | position[other].edges
      let reach = Reach(corners: position[other].openCorners, blocked: forbidden)
      rivals[count] = Rival(reach, blocked: forbidden)
      count += 1
      edges = edges | position[other].edges
      immediate = immediate | reach.one
      contested = contested | reach.two
      distant = distant | reach.four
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
    let covered = (cells & distant).count
    let invasion =
      0.94 * Double(covered) - 0.25 * Double((cells & contested).count)
      + 0.45 * Double((cells & edges).count)
    var denial = 0.0
    if covered > 0 {
      for index in 0..<count {
        denial += rivals[index]!.loss(covering: cells)
      }
    }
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
