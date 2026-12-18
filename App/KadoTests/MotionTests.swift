import Testing

@testable import Kado

struct MotionTests {
  @Test func theMagnetTracksFasterThanTheLiftAndTheBoardHasTimeToSettle() {
    #expect(Motion.magnet.duration < Motion.lift.duration)
    #expect(Motion.lift.duration < Motion.settle.duration)
    #expect(Motion.settle.duration < Motion.travel.duration)
    #expect(Motion.allCases.allSatisfy { $0.seconds > 0 && ($0.bounce ?? 0) < 0.25 })
    #expect(Rhythm.openingCorner(3) < 500)
    #expect(Rhythm.ripple(3) < Rhythm.lesson)
  }
}
