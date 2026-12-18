import XCTest

@MainActor
final class DragPerformanceTests: XCTestCase {
  func testContinuousTravelOverTheGridAndAReturnToTheRackLeaveTheOpeningPlayable() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-reset-state", "-skip-coach"]
    app.launch()
    let play = app.buttons["home.play"]
    XCTAssertTrue(play.waitForExistence(timeout: 20))
    play.tap()
    let single = app.buttons["piece.0"]
    XCTAssertTrue(single.waitForExistence(timeout: 12))
    let board = app.descendants(matching: .any).matching(identifier: "board").firstMatch
    let start = single.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
    let end = board.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.11))
    let options = XCTMeasureOptions()
    options.iterationCount = 3
    measure(
      metrics: [
        XCTHitchMetric(application: app), XCTCPUMetric(application: app), XCTClockMetric(),
      ],
      options: options
    ) {
      start.press(forDuration: 0.10, thenDragTo: end, withVelocity: 150, thenHoldForDuration: 0.40)
    }
    XCTAssertTrue(single.waitForExistence(timeout: 10))
    let corner = board.coordinate(withNormalizedOffset: .init(dx: 0.025, dy: 1))
      .withOffset(.init(dx: 0, dy: 28))
    start.press(forDuration: 0.10, thenDragTo: corner, withVelocity: 250, thenHoldForDuration: 0.60)
    XCTAssertTrue(single.waitForNonExistence(timeout: 10))
  }
}
