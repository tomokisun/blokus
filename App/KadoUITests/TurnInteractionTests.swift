import XCTest

@MainActor
final class TurnInteractionTests: XCTestCase {
  private func launch(_ scenario: String, _ arguments: [String] = []) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments =
      [
        "-scenario", scenario, "-motion-trace", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        "-seed", "714709",
      ] + arguments
    app.launch()
    return app
  }

  func testTheFirstReplyReleasesAnExactPlanThatItCovers() {
    let app = launch("thinking")
    let board = app.descendants(matching: .any)["board"]
    XCTAssertTrue(board.waitForExistence(timeout: 10))
    let piece = app.buttons["piece.2"]
    piece.tap()
    board.coordinate(withNormalizedOffset: .init(dx: 3.5 / 20, dy: 10.5 / 20)).tap()
    XCTAssertTrue(app.buttons["plan.hurry"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["piece.confirm"].exists)
    XCTAssertTrue((board.value as? String)?.contains("Planned") == true)
    captureScreen("plan-before-reply")
    app.buttons["plan.hurry"].tap()
    XCTAssertTrue(app.descendants(matching: .any)["plan.blocked"].waitForExistence(timeout: 6))
    captureScreen("plan-blocked")
    XCTAssertTrue(app.descendants(matching: .any)["game.prompt"].waitForExistence(timeout: 8))
    XCTAssertTrue(piece.exists)
    XCTAssertFalse(app.buttons["piece.confirm"].exists)
    XCTAssertFalse(app.buttons["piece.selected"].exists)
  }

  func testDroppingBeforeGreenMovesMakesAPlanAndNeverAnEarlyMove() {
    let app = launch("opening", ["-human-color", "green", "-hold-reply"])
    let board = app.descendants(matching: .any)["board"]
    XCTAssertTrue(board.waitForExistence(timeout: 10))
    let piece = app.buttons["piece.0"]
    let source = piece.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
    let target = board.coordinate(withNormalizedOffset: .init(dx: 0.025, dy: 0.975))
    source.press(
      forDuration: 0.18, thenDragTo: target, withVelocity: 220, thenHoldForDuration: 0.25)
    let hurry = app.buttons["plan.hurry"]
    XCTAssertTrue(hurry.waitForExistence(timeout: 5))
    XCTAssertTrue(piece.exists)
    XCTAssertFalse(app.buttons["piece.confirm"].exists)
    captureScreen("drag-plan")
    hurry.tap()
    let confirm = app.buttons["piece.confirm"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 10))
    XCTAssertTrue(confirm.isEnabled)
    XCTAssertTrue(piece.exists)
    captureScreen("kept-plan")
    confirm.tap()
    XCTAssertTrue(piece.waitForNonExistence(timeout: 8))
  }

  func testAHurryTapLetsAllThreeExtendedSearchesFinish() {
    let app = launch("thinking", ["-mixed-long-table", "-engine-trace"])
    let board = app.descendants(matching: .any)["board"]
    XCTAssertTrue(board.waitForExistence(timeout: 10))
    board.tap()
    XCTAssertTrue(app.descendants(matching: .any)["game.prompt"].waitForExistence(timeout: 38))
    for seat in 0...3 {
      let value = app.buttons["seat.\(seat)"].value as? String
      XCTAssertTrue(value?.contains("12 pieces left") == true, value ?? "")
    }
  }

  func testScoringTheLastSquareThenPlayingAgainDealsANewColor() async throws {
    let app = launch("last-turn")
    let button = app.buttons["piece.confirm"]
    XCTAssertTrue(button.waitForExistence(timeout: 10))
    button.tap()
    let again = app.buttons["result.again"]
    XCTAssertTrue(again.waitForExistence(timeout: 12))
    let row = app.descendants(matching: .any)["score.0"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    try await Task.sleep(for: .seconds(2))
    XCTAssertTrue(row.label.contains("20"), row.label)
    again.tap()
    XCTAssertTrue(app.descendants(matching: .any)["game.prompt"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["seat.0"].label.contains("You"))
  }

  func testTheLastUnplayedPiecesLeaveARealNegativeScore() async throws {
    let app = launch("last-turn", ["-human-color", "red"])
    let button = app.buttons["piece.confirm"]
    XCTAssertTrue(button.waitForExistence(timeout: 10))
    button.tap()
    let row = app.descendants(matching: .any)["score.2"]
    XCTAssertTrue(row.waitForExistence(timeout: 14))
    try await Task.sleep(for: .seconds(2))
    XCTAssertTrue(row.label.contains("20"), row.label)
    XCTAssertTrue(app.staticTexts["result.placement"].label.contains("Second"))
  }
}
