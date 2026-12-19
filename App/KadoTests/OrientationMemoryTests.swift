import Foundation
import KadoRules
import Testing

@testable import Kado

struct OrientationMemoryTests {
  @Test func everyFacingNeedsThreePlacementsAndAClearLeadForItsOwnPiece() throws {
    for facing in Piece.allCases.flatMap(\.orientations) {
      var memory = OrientationMemory()
      let piece = facing.piece
      memory.record(facing)
      memory.record(facing)
      #expect(memory.preferred(for: piece) == piece.initialOrientation)
      memory.record(piece.initialOrientation)
      #expect(memory.preferred(for: piece) == facing)
      let data = try JSONEncoder().encode(memory)
      #expect(try JSONDecoder().decode(OrientationMemory.self, from: data) == memory)
      for other in Piece.allCases where other != piece {
        #expect(memory.preferred(for: other) == other.initialOrientation)
      }
      memory.record(piece.initialOrientation)
      #expect(memory.preferred(for: piece) == piece.initialOrientation)
    }
  }

  @Test func yearsOfPlayStayBoundedAndAChangedPreferenceCanStillWin() {
    var memory = OrientationMemory()
    let base = Piece.f5.initialOrientation
    let mirror = base.flippedHorizontally()
    for _ in 0..<5000 { memory.record(mirror) }
    #expect(memory.preferred(for: .f5) == mirror)
    for _ in 0..<241 { memory.record(base) }
    #expect(memory.preferred(for: .f5) == base)
  }

  @Test func incompatibleShapesAndOversizedCountersCannotBecomeInitialOrientations() throws {
    let valid = try JSONDecoder().decode(
      [[Int]].self, from: JSONEncoder().encode(OrientationMemory()))
    for row in [[-1, 0], [241, 0], [200, 100], [0, 0, 0], []] {
      var bad = valid
      bad[1] = row
      let bytes = try JSONEncoder().encode(bad)
      #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(OrientationMemory.self, from: bytes)
      }
    }
  }
}
