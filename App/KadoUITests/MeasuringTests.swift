import XCTest

@MainActor
final class MeasuringTests: XCTestCase {
  func testFiveInstantResignationsKeepTheOpeningTipAndZeroOfFiveMeasuringProgress() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-reset-state", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
    app.launch()
    let play = app.buttons["home.play"]
    XCTAssertTrue(play.waitForExistence(timeout: 15))
    play.tap()
    for index in 0..<5 {
      let prompt = app.descendants(matching: .any).matching(identifier: "game.prompt").firstMatch
      XCTAssertTrue(prompt.waitForExistence(timeout: 6))
      XCTAssertTrue(prompt.label.contains("ドラッグ"))
      app.buttons["game.menu"].tap()
      let resign = app.buttons["投了する"]
      XCTAssertTrue(resign.waitForExistence(timeout: 5))
      resign.tap()
      let accept = app.buttons["confirmation.accept"]
      XCTAssertTrue(accept.waitForExistence(timeout: 6))
      if index == 0 { captureScreen("evidence-ja-resign") }
      accept.tap()
      let again = app.buttons["result.again"]
      XCTAssertTrue(again.waitForExistence(timeout: 6))
      let rating = app.descendants(matching: .any).matching(identifier: "result.rating").firstMatch
      XCTAssertEqual(rating.label, "計測中")
      XCTAssertEqual(rating.value as? String, "0/5")
      let reason = app.staticTexts["result.notMeasured"]
      XCTAssertTrue(reason.exists)
      XCTAssertTrue(reason.label.contains("8手未満"), reason.label)
      if index < 4 { again.tap() }
    }
    captureScreen("evidence-ja-five-resignations")
    app.buttons["result.home"].tap()
    let value = app.descendants(matching: .any).matching(identifier: "home.rating").firstMatch
    XCTAssertTrue((value.value as? String)?.contains("0/5") == true)
    captureScreen("evidence-ja-home-after-five")
  }
}
