import Testing

@testable import Kado

struct MotionTests {
  @Test func theToolsClearBeforeTheNoticeUsesTheSecondHalfOfTheDissolve() {
    #expect(Rhythm.shortFadeSeconds * 2 == Motion.dissolve.seconds)
    #expect(Motion.dissolve.duration * 2 < Rhythm.review)
    #expect(Motion.dissolve.duration < .milliseconds(Rhythm.planNotice))
  }

  @Test func freshCornersFinishFadingBeforeEvenAHurriedOpponentCanLand() {
    var tempo = PlayingTempo()
    for _ in 0..<5 { tempo.hurry() }
    for hurry in [true, false] {
      let reply = TurnPace(
        speed: .fast, rival: false, hurrying: hurry, playingOut: false, tempo: tempo)
      #expect(Rhythm.seatChange + .seconds(Rhythm.shortFadeSeconds) < reply.interval)
    }
  }

  @Test func theMagnetTracksFasterThanTheLiftAndTheBoardHasTimeToSettle() {
    #expect(Motion.magnet.duration < Motion.lift.duration)
    #expect(Motion.lift.duration < Motion.settle.duration)
    #expect(Motion.settle.duration < Motion.travel.duration)
    #expect(Motion.allCases.allSatisfy { $0.seconds > 0 && ($0.bounce ?? 0) < 0.25 })
    #expect(Rhythm.openingCorner(3) < 500)
    #expect(Rhythm.ripple(3) < Rhythm.lesson)
  }
}
