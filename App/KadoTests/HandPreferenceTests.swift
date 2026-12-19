import Foundation
import Testing

@testable import Kado

struct HandPreferenceTests {
  @Test func offCenterTouchesOutweighReachAndNeutralTouchesGiveNoSignal() {
    let board = CGRect(x: 10, y: 80, width: 360, height: 360)
    let slot = CGRect(x: 165, y: 470, width: 50, height: 52)
    func side(_ x: CGFloat, in slot: CGRect) -> ThumbSide? {
      ThumbSide(touch: .init(x: x, y: slot.midY), in: slot, board: board)
    }
    #expect(side(190, in: slot) == nil)
    #expect(side(100, in: slot) == nil)
    #expect(side(180, in: slot) == .left)
    #expect(side(200, in: slot) == .right)
    let edge = slot.offsetBy(dx: 150, dy: 0)
    #expect(side(340, in: edge) == .right)
    #expect(side(330, in: edge) == .left)
    let other = slot.offsetBy(dx: -150, dy: 0)
    #expect(side(40, in: other) == .left)
    #expect(side(50, in: other) == .right)
  }

  @Test func aConsistentHandWinsAndAnOccasionalReachCannotRearrangeTheToolbar() throws {
    var preference = HandPreference()
    for _ in 0..<4 { preference.record(.left) }
    #expect(preference.side == .right)
    preference.record(.left)
    #expect(preference.side == .left)
    for _ in 0..<1000 { preference.record(.left) }
    for _ in 0..<9 { preference.record(.right) }
    #expect(preference.side == .left)
    let data = try JSONEncoder().encode(preference)
    var resumed = try JSONDecoder().decode(HandPreference.self, from: data)
    #expect(resumed == preference)
    for _ in 0..<5 { resumed.record(.right) }
    #expect(resumed.side == .right)
  }

  @Test(arguments: [Int.min, -10, 5, 10, Int.max])
  func anImpossibleBalanceIsRejectedBeforeAnotherTouch(_ value: Int) throws {
    let bytes = try JSONSerialization.data(withJSONObject: ["side": "left", "evidence": value])
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(HandPreference.self, from: bytes)
    }
  }
}
