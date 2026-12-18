import XCTest

@MainActor
final class AccessibilityTests: XCTestCase {
  func testTheLastMoveCardSelectsBlueMove67FirstAtMaximumTextSize() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-scenario", "final-board", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let last = app.buttons["board.last"]
    XCTAssertTrue(last.waitForExistence(timeout: 12))
    let summary = last.value as? String
    XCTAssertTrue(summary?.hasPrefix("Move 67,") == true)
    last.tap()
    let selected = app.buttons["details.move.67"]
    XCTAssertTrue(selected.waitForExistence(timeout: 10))
    XCTAssertEqual(selected.label, summary)
    XCTAssertTrue(selected.isSelected)
    XCTAssertTrue(selected.isHittable)
    captureScreen("last-67-maximum")
    selected.tap()
    let cell = app.staticTexts["cell.occupant"]
    XCTAssertTrue(cell.waitForExistence(timeout: 10))
    XCTAssertTrue(cell.label.contains("Move 67"))
  }

  func testAnOpponentMoveOpensItsOccupiedSquareAndReturnsToTheSameTurn() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-scenario", "midgame", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let seat = app.buttons["seat.0"]
    XCTAssertTrue(seat.waitForExistence(timeout: 12))
    let summary = seat.value as? String
    seat.tap()
    let moves = app.buttons["Moves"]
    XCTAssertTrue(moves.waitForExistence(timeout: 8))
    moves.tap()
    let order = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Move "))
    let first = order.element(boundBy: 0)
    XCTAssertTrue(first.waitForExistence(timeout: 6))
    for index in 0..<3 {
      XCTAssertTrue(order.element(boundBy: index).label.hasPrefix("Move \(index + 30),"))
    }
    XCTAssertTrue(order.element(boundBy: 3).label.hasPrefix("Move 29,"))
    captureScreen("evidence-moves")
    first.tap()
    let occupant = app.staticTexts["cell.occupant"]
    XCTAssertTrue(occupant.waitForExistence(timeout: 8))
    XCTAssertTrue(occupant.label.contains("Yellow diamond"))
    captureScreen("evidence-occupied")
    app.buttons["details.done"].tap()
    XCTAssertTrue(seat.waitForExistence(timeout: 8))
    XCTAssertEqual(seat.value as? String, summary)
  }

  func testBoardDetailsCanPreviewACellAndReturnToConfirmation() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-reset-state", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["home.play"].waitForExistence(timeout: 15))
    app.buttons["home.play"].tap()
    app.buttons["piece.0"].tap()
    let selected = app.buttons["piece.selected"]
    XCTAssertTrue(selected.label.contains("Single square"))
    XCTAssertNotEqual(selected.label, app.buttons["piece.rotate"].label)
    app.buttons["seat.0"].tap()
    let cells = app.buttons["Squares"]
    XCTAssertTrue(cells.waitForExistence(timeout: 10))
    captureScreen("evidence-players")
    cells.tap()
    let preview = app.buttons["cell.preview"]
    XCTAssertTrue(preview.waitForExistence(timeout: 10))
    captureScreen("evidence-squares")
    preview.tap()
    let confirm = app.buttons["piece.confirm"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 10))
    XCTAssertTrue(confirm.isEnabled)
    confirm.tap()
    XCTAssertTrue(app.buttons["piece.0"].waitForNonExistence(timeout: 8))
  }

  func testHomeAndPreciseInputExposeLabelsAndUsableTargets() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "-reset-state", "-skip-coach", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    let play = app.buttons["home.play"]
    XCTAssertTrue(play.waitForExistence(timeout: 15))
    let checks: XCUIAccessibilityAuditType = [
      .sufficientElementDescription, .hitRegion, .textClipped,
    ]
    try app.performAccessibilityAudit(for: checks)
    play.tap()
    let tile = app.buttons["piece.0"]
    XCTAssertTrue(tile.waitForExistence(timeout: 15))
    tile.tap()
    app.buttons["piece.locate"].tap()
    let confirm = app.buttons["piece.confirm"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 15))
    try app.performAccessibilityAudit(for: checks)
    XCTAssertTrue(confirm.isEnabled)
    let board = app.descendants(matching: .any).matching(identifier: "board").firstMatch
    XCTAssertTrue((board.value as? String)?.contains("Row 20, column 1") == true)
  }
}
