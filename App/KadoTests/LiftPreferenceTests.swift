import Foundation
import KadoRules
import Testing

@testable import Kado

struct LiftPreferenceTests {
  private func move(_ row: Int, column: Int = 9, piece: Piece = .v3) -> Move {
    Move(orientation: piece.initialOrientation, origin: Cell(row: row, column: column))
  }

  @Test func twoConsistentNearbyCorrectionsStartAChangeOfTwoPointsAtATime() throws {
    var lift = LiftPreference()
    for other in [move(9, column: 13), move(7), move(8, piece: .v5), move(10)] {
      lift.recordCorrection(from: move(10), to: other)
    }
    #expect(lift == LiftPreference())
    lift.recordCorrection(from: move(10), to: move(9))
    #expect(lift.extraClearance == 0)
    let data = try JSONEncoder().encode(lift)
    var restored = try JSONDecoder().decode(LiftPreference.self, from: data)
    #expect(restored == lift)
    restored.recordCorrection(from: move(10), to: move(8, column: 10))
    #expect(restored.extraClearance == 2)
    for _ in 0..<1000 { restored.recordCorrection(from: move(10), to: move(9)) }
    #expect(restored.extraClearance == 16)
    restored.recordCorrection(from: move(10), to: move(11))
    #expect(restored.extraClearance == 16)
    for _ in 0..<1000 { restored.recordCorrection(from: move(10), to: move(11)) }
    #expect(restored.extraClearance == -4)
  }

  @Test func outOfRangeOffsetsAndCorruptDirectionNeverReachTheDragGeometry() throws {
    for (points, direction) in [(-6, 0), (1, 0), (18, 0), (Int.min, 1), (0, 2), (0, Int.max)] {
      let data = try JSONEncoder().encode(["points": points, "direction": direction])
      #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(LiftPreference.self, from: data)
      }
    }
  }
}
