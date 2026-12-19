import Testing

@testable import Kado

struct PlacementToolTests {
  @Test(arguments: [ThumbSide.left, .right])
  func theThumbPairStaysAtTheSameEdgeAndHurryNeverTurnsIntoConfirm(_ thumb: ThumbSide) {
    for previewing in [true, false] {
      for offscreen in [true, false] {
        let plan = PlacementTool.row(
          thumb: thumb, previewing: previewing, planning: true, offscreen: offscreen)
        let turn = PlacementTool.row(
          thumb: thumb, previewing: previewing, planning: false, offscreen: offscreen)
        #expect(plan.count == 5)
        #expect(!plan.contains(.confirm))
        #expect(turn.contains(.confirm) == (previewing && !offscreen))
        for row in [plan, turn] {
          let edge = thumb == .right ? Array(row.suffix(2)) : Array(row.prefix(2).reversed())
          #expect(edge == [.rotate, .flip])
          #expect(row[row.count / 2] == .selected)
          #expect(row.contains(.reveal) == (previewing && offscreen))
        }
        if let hurry = plan.firstIndex(of: .hurry), let commit = turn.firstIndex(of: .confirm) {
          #expect((hurry < plan.count / 2) != (commit < turn.count / 2))
        }
      }
    }
  }
}
