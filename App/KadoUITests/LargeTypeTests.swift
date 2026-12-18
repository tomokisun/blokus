import XCTest

@MainActor
final class LargeTypeTests: XCTestCase {
  func testTheRivalLevelAndPinnedActionsRemainReachableAtTheLargestSize() {
    continueAfterFailure = false
    for language in ["en", "ja"] {
      inspect("home-progress", language: language, action: "home.play")
      inspect("result-win", language: language, action: "result.again")
    }
  }

  private func inspect(_ scenario: String, language: String, action: String) {
    let app = XCUIApplication()
    app.launchArguments = [
      "-scenario", scenario, "-neural-table", "-AppleLanguages", "(\(language))",
      "-AppleLocale", language == "en" ? "en_US" : "ja_JP",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let button = app.buttons[action]
    XCTAssertTrue(button.waitForExistence(timeout: 12))
    XCTAssertTrue(button.isHittable)
    let scroll = app.scrollViews.firstMatch
    XCTAssertTrue(scroll.waitForExistence(timeout: 5))
    scroll.swipeUp(velocity: .fast)
    if scenario == "result-win" {
      scroll.swipeUp(velocity: .fast)
    }
    let level = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "Lv 26"))
      .allElementsBoundByIndex.last
    XCTAssertTrue(level?.exists == true)
    XCTAssertTrue(button.isHittable)
    XCTAssertTrue(app.frame.contains(button.frame))
    captureScreen("large-\(language)-\(scenario)-bottom")
  }
}
