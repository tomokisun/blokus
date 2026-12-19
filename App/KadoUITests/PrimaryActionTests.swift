import XCTest

@MainActor
final class PrimaryActionTests: XCTestCase {
  func testPlayAtEveryEnglishTextSize() { exercise("home-progress", in: "en") }
  func testPlayAtEveryJapaneseTextSize() { exercise("home-progress", in: "ja") }
  func testPlayAgainAtEveryEnglishTextSize() { exercise("result-win", in: "en") }
  func testPlayAgainAtEveryJapaneseTextSize() { exercise("result-win", in: "ja") }

  private func exercise(_ scenario: String, in language: String) {
    continueAfterFailure = false
    let home = scenario == "home-progress"
    let sizes = [
      "XS", "S", "M", "L", "XL", "XXL", "XXXL", "AccessibilityM", "AccessibilityL",
      "AccessibilityXL", "AccessibilityXXL", "AccessibilityXXXL",
    ]
    let app = XCUIApplication()
    for size in sizes {
      let context = "\(language)-\(size)-\(scenario)"
      app.launchArguments = [
        "-scenario", scenario, "-neural-table", "-skip-coach",
        "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "ja_JP",
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)",
      ]
      app.launch()
      let button = app.buttons[home ? "home.play" : "result.again"]
      XCTAssertTrue(button.waitForExistence(timeout: 15), context)
      XCTAssertTrue(button.isHittable, context)
      XCTAssertTrue(app.frame.contains(button.frame), "\(context) \(button.frame)")
      XCTAssertGreaterThanOrEqual(button.frame.height, 44, context)
      XCTAssertFalse(button.label.isEmpty, context)
      if home, size.hasPrefix("Accessibility") {
        for seat in 1...3 {
          let opponent = app.descendants(matching: .any)["table.opponent.\(seat)"]
          XCTAssertTrue(opponent.exists, context)
          XCTAssertTrue(app.frame.contains(opponent.frame), context)
          XCTAssertLessThanOrEqual(opponent.frame.maxY, button.frame.minY, context)
          XCTAssertTrue(opponent.label.contains(seat == 2 ? "26" : "25"), opponent.label)
        }
      }
      print("Primary", context, button.frame, button.label)
      captureScreen(context)
      button.tap()
      XCTAssertTrue(app.buttons["piece.0"].waitForExistence(timeout: 10), context)
      if home {
        for index in 0..<4 {
          let seat = app.buttons["seat.\(index)"]
          XCTAssertTrue(seat.isHittable, context)
          XCTAssertTrue((seat.value as? String)?.contains("21") == true, context)
          if index > 0 { XCTAssertTrue(seat.label.contains(index == 2 ? "26" : "25"), context) }
        }
        captureScreen("\(language)-\(size)-header")
      }
    }
  }
}
