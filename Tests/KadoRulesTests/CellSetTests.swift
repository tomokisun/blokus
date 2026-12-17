import Testing

@testable import KadoRules

struct CellSetTests {
  @Test func everyBoardCellHasExactlyItsGeometricNeighborsAcrossWordAndRowBoundaries() {
    var entireBoard = CellSet()
    for row in 0..<14 {
      for column in 0..<14 {
        let cell = Cell(row: row, column: column)
        let singleton = CellSet(cell)
        var edges = Set<Cell>()
        var corners = Set<Cell>()
        for dy in -1...1 {
          for dx in -1...1 {
            let other = Cell(row: row + dy, column: column + dx)
            guard other.isOnBoard else { continue }
            switch abs(dx) + abs(dy) {
            case 1: edges.insert(other)
            case 2: corners.insert(other)
            default: break
            }
          }
        }
        #expect(Set(singleton.edges) == edges)
        #expect(Set(singleton.diagonals) == corners)
        #expect(Set(singleton.neighbors) == edges.union(corners))
        #expect(singleton.contains(cell))
        #expect(entireBoard.intersects(singleton) == false)
        entireBoard = entireBoard | singleton
      }
    }
    #expect(entireBoard.count == 196)
    #expect(Set(entireBoard).count == 196)
    #expect(entireBoard.neighbors == entireBoard)
    #expect(entireBoard.contains(Cell(row: 13, column: 14)) == false)
  }
}
