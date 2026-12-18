import KadoAI
import KadoRules
import Testing

@testable import KadoNeural

struct BoardTensorTests {
  @Test func everyBatchedPlaneExpandsToExactlyOneOrZeroAtItsOwnOffset() throws {
    var position = Position()
    for ply in 0..<40 {
      let moves = position.legalMoves()
      try position.play(moves[(ply * 177 + 11) % moves.count])
    }
    for player in Player.allCases {
      let sample = PositionFeatures(position, perspective: BoardPerspective(player))
      var data = [Float](repeating: -1, count: BoardTensor.stride + 2)
      data.withUnsafeMutableBufferPointer { buffer in
        BoardTensor.write(sample, into: buffer.baseAddress!.advanced(by: 1))
      }
      #expect(data.first == -1)
      #expect(data.last == -1)
      let expected = (0..<PositionFeatures.planes).flatMap { plane in
        sample.cells.map { Float(($0 >> plane) & 1) }
      }
      #expect(data.dropFirst().dropLast().elementsEqual(expected))
    }
  }
}
