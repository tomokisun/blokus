import XCTest

@MainActor
final class PlanTests: XCTestCase {
  private func start() -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-scenario", "opening", "-human-color", "green", "-seed", "5098", "-hold-reply",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["game.thinking"].waitForExistence(timeout: 10))
    return app
  }

  func testPlanningWithTheLocatorAndInspectorNeedsASeparateConfirmation() {
    let app = start()
    let piece = app.buttons["piece.1"]
    XCTAssertTrue(piece.isEnabled)
    piece.tap()
    app.buttons["piece.rotate"].tap()
    app.buttons["piece.flip"].tap()
    app.buttons["piece.locate"].tap()
    let board = app.descendants(matching: .any)["board"]
    XCTAssertTrue((board.value as? String)?.contains("Planned") == true)
    let before = board.value as? String
    app.buttons["seat.3"].tap()
    app.buttons["Squares"].tap()
    app.buttons["cell.preview"].tap()
    XCTAssertTrue(app.buttons["plan.hurry"].waitForExistence(timeout: 10))
    XCTAssertEqual(board.value as? String, before)
    XCTAssertFalse(app.buttons["piece.confirm"].exists)
    XCTAssertFalse(app.buttons["piece.locate"].exists)
    XCTAssertFalse(app.buttons["piece.adjust"].exists)
    for control in ["cancel", "rotate", "selected", "flip"] {
      XCTAssertTrue(app.buttons["piece.\(control)"].isHittable)
    }
    captureScreen("uncommitted-plan")
    app.buttons["plan.hurry"].tap()
    let confirm = app.buttons["piece.confirm"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 10))
    XCTAssertTrue(confirm.isEnabled)
    XCTAssertTrue(app.buttons["piece.locate"].isHittable)
    XCTAssertTrue(app.buttons["piece.adjust"].isHittable)
    XCTAssertTrue(piece.exists)
    XCTAssertTrue((board.value as? String)?.contains("Row 20, column 1") == true)
    captureScreen("ready-plan")
    confirm.tap()
    XCTAssertTrue(piece.waitForNonExistence(timeout: 10))
  }

  func testABoardTapHurriesAnUnselectedComputerTurn() {
    let app = start()
    app.descendants(matching: .any)["board"].tap()
    XCTAssertTrue(app.descendants(matching: .any)["game.prompt"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["piece.0"].exists)
  }
}
