import Testing

@testable import KadoRules

struct FootprintTests {
  @Test func eachPlacementHasItsOwnKeyAndTheSameCellsAsItsOrientation() {
    var seen = Set<UInt32>()
    for piece in Piece.allCases {
      for orientation in piece.orientations {
        for row in 0...(Cell.boardSize - orientation.height) {
          for column in 0...(Cell.boardSize - orientation.width) {
            let origin = Cell(row: row, column: column)
            let move = Move(orientation: orientation, origin: origin)
            let placement = Placement(move)
            let expected = move.cells.reduce(CellSet()) { $0 | CellSet($1) }
            guard placement.move == move, placement.cells == expected,
              placement.catalogueIndex < 1 << 17, seen.insert(placement.catalogueIndex).inserted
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
