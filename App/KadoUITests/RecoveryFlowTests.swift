import XCTest

@MainActor
final class RecoveryFlowTests: XCTestCase {
  func testRetryAndCancelKeepRecoveryAvailableAndRepairOnlyDiscardsTheDamagedMatch() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    let english = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchArguments = ["-scenario", "home-progress"] + english
    app.launch()
    let original = app.descendants(matching: .any)["home.rating"]
    XCTAssertTrue(original.waitForExistence(timeout: 15))
    let expectedRating = try XCTUnwrap(original.value as? String)
    XCTAssertFalse(expectedRating.isEmpty)
    app.terminate()
    app.launchArguments = ["-scenario", "damaged-save"] + english
    app.launch()
    let retry = app.buttons["recovery.retry"]
    let repair = app.buttons["recovery.repair"]
    XCTAssertTrue(retry.waitForExistence(timeout: 15))
    XCTAssertEqual(repair.label, "Discard this game")
    retry.tap()
    XCTAssertTrue(app.staticTexts["recovery.notice"].waitForExistence(timeout: 5))
    retry.tap()
    XCTAssertFalse(app.buttons["home.play"].exists)
    repair.tap()
    let accept = app.buttons["confirmation.accept"]
    XCTAssertTrue(accept.waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["confirmation.body"].label.contains("backed up"))
    captureScreen("evidence-repair")
    app.buttons["confirmation.cancel"].tap()
    XCTAssertTrue(accept.waitForNonExistence(timeout: 5))
    XCTAssertTrue(retry.exists)
    repair.tap()
    XCTAssertTrue(accept.waitForExistence(timeout: 6))
    accept.tap()
    let play = app.buttons["home.play"]
    XCTAssertTrue(play.waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["home.resume"].exists)
    captureScreen("evidence-repaired")
    let rating = app.descendants(matching: .any)["home.rating"]
    XCTAssertEqual(rating.value as? String, expectedRating)
    app.buttons["home.settings"].tap()
    let hints = app.switches["settings.hints"]
    XCTAssertTrue(hints.waitForExistence(timeout: 8))
    XCTAssertEqual(hints.value as? String, "0")
    let haptics = app.buttons["settings.haptics"]
    XCTAssertTrue(
      haptics.label.contains("Off") || haptics.value as? String == "Off", haptics.debugDescription)
    app.buttons["panel.done"].tap()
    play.tap()
    XCTAssertTrue(app.buttons["piece.0"].waitForExistence(timeout: 10))
  }
}
