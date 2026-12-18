import Testing

@testable import KadoRules

struct FootprintTests {
  @Test func everyPlacementUsesTheSameCellsAndContactsAsItsOrientation() {
    for piece in Piece.allCases {
      for orientation in piece.orientations {
        for row in 0...(Cell.boardSize - orientation.height) {
          for column in 0...(Cell.boardSize - orientation.width) {
            let origin = Cell(row: row, column: column)
            let move = Move(orientation: orientation, origin: origin)
            let placement = Placement(move)
            let expected = move.cells.reduce(CellSet()) { $0 | CellSet($1) }
            let footprint = placement.footprint
            guard placement.move == move, footprint.cells == expected,
              footprint.edges == expected.edges, footprint.diagonals == expected.diagonals
            else {
              Issue.record("Unexpected footprint for \(move)")
              return
            }
          }
        }
      }
    }
  }
}
