import KadoRules

struct Influence {
  let corners: CellSet
  let near: CellSet
  let reach: CellSet

  init(corners: CellSet, blocked: CellSet) {
    self.corners = corners
    near = (corners | corners.edges) - blocked
    reach = (near | near.neighbors) - blocked
  }

  var potential: Double {
    0.42 * Double(corners.count) + 0.115 * Double(near.count) + 0.095 * Double(reach.count)
  }
}

struct Evaluation {
  private let owned: Influence
  private let blocked: CellSet
  private let pressure: CellSet
  private let threats: CellSet
  private let enemyCorners: CellSet
  private let piecesLeft: Int
  private let previousPotential: Double
  private let sheltered: CellSet

  init(_ position: Position, for player: Player) {
    let state = position[player]
    blocked = position.occupied | state.edges
    owned = Influence(corners: state.openCorners, blocked: blocked)
    previousPotential = owned.potential
    piecesLeft = state.inventory.piecesLeft
    sheltered = state.edges.neighbors
    var approaches = CellSet()
    var contested = CellSet()
    var corners = CellSet()
    var opponent = player.next
    while opponent != player {
      let rival = position[opponent]
      if !rival.isOut {
        let influence = Influence(
          corners: rival.openCorners, blocked: position.occupied | rival.edges)
        approaches = approaches | influence.reach
        contested = contested | influence.near
        corners = corners | influence.corners
      }
      opponent = opponent.next
    }
    pressure = approaches
    threats = contested
    enemyCorners = corners
  }

  func value(of placement: Placement, skill: Double) -> Double {
    let piece = placement.orientation.piece
    let footprint = placement.footprint
    let cells = footprint.cells
    if piecesLeft == 1 {
      return Double(piece.size) + (piece == .monomino ? 20 : 15)
    }
    let unavailable = blocked | cells | footprint.edges
    let corners = (owned.corners | footprint.diagonals) - unavailable
    let future = Influence(corners: corners, blocked: unavailable)
    let expansion = future.potential - previousPotential
    let frontier = Double((corners - owned.near).count)
    let denial =
      1.05 * Double((cells & enemyCorners).count)
      + 0.32 * Double((cells & threats).count) + 0.18 * Double((cells & pressure).count)
    let centrality = Double((cells & Self.middle).count + (cells & Self.center).count)
    let scheduling = Double(piece.size) * 1.45 + piece.difficulty
    let strategy = scheduling + expansion + 0.38 * frontier + denial + 0.12 * centrality
    let collapse = corners.isEmpty ? 8.0 : 0
    if skill == 1 { return strategy - collapse }
    let tidy = Double((cells & sheltered).count) * 0.30 + Double((cells & Self.rim).count) * 0.19
    let simple =
      tidy + piece.familiarity + min(1.0, Double(corners.count) * 0.25)
    return simple + skill * (strategy - simple) - collapse
  }

  private static let rim = region { row, column in
    row == 0 || column == 0 || row == 19 || column == 19
  }
  private static let middle = region { row, column in
    (4..<16).contains(row) && (4..<16).contains(column)
  }
  private static let center = region { row, column in
    (7..<13).contains(row) && (7..<13).contains(column)
  }

  private static func region(where include: (Int, Int) -> Bool) -> CellSet {
    var mask = CellSet()
    for row in 0..<Cell.boardSize {
      for column in 0..<Cell.boardSize where include(row, column) {
        mask = mask | CellSet(Cell(row: row, column: column))
      }
    }
    return mask
  }
}

extension Piece {
  fileprivate var difficulty: Double {
    switch self {
    case .x5, .f5, .w5, .u5: 0.60
    case .i5, .t5, .z5, .v5: 0.40
    case .n5, .y5, .l5: 0.15
    case .monomino: -0.95
    case .domino: -0.30
    default: 0
    }
  }

  var familiarity: Double {
    switch self {
    case .monomino: -1.7
    case .domino: 0.0
    case .i3, .v3: 2.25
    case .o4, .i4, .l4: 1.95
    case .t4, .z4: 1.6
    case .p5, .i5, .l5: 0.9
    default: 0.25
    }
  }
}
