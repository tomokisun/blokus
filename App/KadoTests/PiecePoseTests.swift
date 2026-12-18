import KadoRules
import Testing

@testable import Kado

struct PiecePoseTests {
  @Test(arguments: Piece.allCases)
  func localHingesAlwaysMirrorTheScreenHorizontallyAfterAnyTurn(_ piece: Piece) {
    for source in piece.orientations {
      var pose = PiecePose(source)
      for spin in 0...7 {
        for _ in 0...1 {
          let previous = pose.facing
          pose.mirror()
          let rendered = source.cells.map { square in
            var row =
              pose.verticalFlips.isMultiple(of: 2) ? square.row : source.height - 1 - square.row
            var column =
              pose.horizontalFlips.isMultiple(of: 2)
              ? square.column : source.width - 1 - square.column
            var height = source.height
            var width = source.width
            for _ in 0..<spin {
              (row, column) = (column, height - 1 - row)
              swap(&width, &height)
            }
            return Cell(row: row, column: column)
          }
          #expect(pose.quarterTurns == spin)
          #expect(pose.facing == previous.flippedHorizontally())
          #expect(Set(rendered) == Set(pose.facing.cells))
        }
        pose.rotate()
      }
    }
  }
}
