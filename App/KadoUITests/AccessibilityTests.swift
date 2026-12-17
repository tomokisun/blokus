import XCTest

@MainActor
final class AccessibilityTests: XCTestCase {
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
