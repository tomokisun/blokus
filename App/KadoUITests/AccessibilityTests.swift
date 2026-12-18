import XCTest

@MainActor
final class AccessibilityTests: XCTestCase {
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
