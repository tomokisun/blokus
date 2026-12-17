import Foundation
import KadoRules
import Testing

struct PieceTests {
  @Test func theFullSetHasTwentyOneFreePiecesAndNinetyOneDistinctFixedShapes() {
    let pieces = Piece.allCases
    let orientations = pieces.flatMap(\.orientations)
    #expect(pieces.count == 21)
    let sizes = (1...5).map { size in pieces.count { $0.size == size } }
    #expect(sizes == [1, 1, 2, 5, 12])
    #expect(pieces.map(\.size).reduce(0, +) == 89)
    #expect(orientations.count == 91)
    #expect(Set(orientations.map { Set($0.cells) }).count == 91)
  }

  @Test(arguments: Piece.allCases)
  func everyOrientationIsConnectedTightlyBoundedAndReversible(_ piece: Piece) throws {
    for facing in piece.orientations {
      let cells = facing.cells
      #expect(Set(cells).count == piece.size)
      #expect(cells.map(\.row).min() == 0)
      #expect(cells.map(\.column).min() == 0)
      #expect(cells.map(\.row).max() == facing.height - 1)
      #expect(cells.map(\.column).max() == facing.width - 1)
      var reached: Set = [try #require(cells.first)]
      for _ in 1..<piece.size {
        for cell in cells
        where reached.contains(where: {
          abs($0.row - cell.row) + abs($0.column - cell.column) == 1
        }) {
          reached.insert(cell)
        }
      }
      #expect(reached.count == piece.size)
      #expect(facing.flippedHorizontally().flippedHorizontally() == facing)
      #expect((0..<4).reduce(facing) { current, _ in current.rotatedClockwise() } == facing)
      let data = try JSONEncoder().encode(facing)
      #expect(try JSONDecoder().decode(Orientation.self, from: data) == facing)
    }
  }

  @Test func aDamagedSaveCannotCreateANonexistentOrientation() {
    let data = Data(#"{"piece":0,"index":7}"#.utf8)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Orientation.self, from: data)
    }
  }
}
