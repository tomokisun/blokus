import Testing

@testable import KadoRules

struct CellSetTests {
  @Test func everyBoardCellHasExactlyItsGeometricNeighborsAcrossWordAndRowBoundaries() {
    var entireBoard = CellSet()
    for row in 0..<20 {
      for column in 0..<20 {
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
        #expect(entireBoard.intersects(singleton))
        #expect(singleton.intersects(entireBoard))
      }
    }
    var bits: [Int] = []
    entireBoard.forEachBit { bits.append($0) }
    #expect(bits == entireBoard.map(\.bitIndex))
    for player in Player.allCases {
      let view = BoardPerspective(player)
      let indices = view.screenIndices
      #expect(bits.map { indices[$0] } == entireBoard.map { view.index(of: $0) })
    }
    #expect(entireBoard.count == 400)
    #expect(Set(entireBoard).count == 400)
    #expect(entireBoard.neighbors == entireBoard)
    #expect(entireBoard.contains(Cell(row: 19, column: 20)) == false)
  }
}
