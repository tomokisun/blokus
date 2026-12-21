import XCTest

extension PlayTests {
  #if DEBUG
    func testTheTwoResumeActionsRestoreDifferentGamesAfterTermination() {
      continueAfterFailure = false
      let app = XCUIApplication()
      let arguments = [
        "-human-color", "blue", "-skip-coach", "-fast", "-seed", "1911",
        "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      ]
      app.launchArguments = arguments + ["-reset-state"]
      app.launch()
      tap("home.play", in: app)
      let prompt = element("game.prompt", in: app)
      func place(_ piece: Int) {
        tap("piece.\(piece)", in: app)
        tap("piece.locate", in: app)
        tap("piece.confirm", in: app)
        XCTAssertTrue(prompt.waitForExistence(timeout: 12))
      }
      func home() {
        tap("game.menu", in: app)
        app.buttons["Home"].tap()
        XCTAssertTrue(app.buttons["home.resume"].waitForExistence(timeout: 8))
      }
      place(0)
      home()
      let before = element("home.rating", in: app).value as? String
      tap("home.practice", in: app)
      tap("practice.level.7", in: app)
      tap("practice.play", in: app)
      place(17)
      app.terminate()
      app.launchArguments = arguments
      app.launch()
      let practice = app.buttons["home.practice"]
      XCTAssertTrue(practice.waitForExistence(timeout: 12))
      XCTAssertEqual(practice.label, "Resume practice")
      XCTAssertTrue(app.buttons["home.resume"].exists)
      XCTAssertEqual(element("home.rating", in: app).value as? String, before)
      captureScreen("practice-en-both-saved")
      practice.tap()
      XCTAssertTrue(prompt.waitForExistence(timeout: 12))
      XCTAssertFalse(app.buttons["piece.17"].exists)
      XCTAssertTrue(app.buttons["piece.0"].exists)
      for index in 1...3 { XCTAssertTrue(app.buttons["seat.\(index)"].label.contains("Lv 7")) }
      tap("game.menu", in: app)
      app.buttons["Resign"].tap()
      tap("confirmation.accept", in: app)
      tap("result.again", in: app)
      XCTAssertTrue(prompt.waitForExistence(timeout: 12))
      XCTAssertTrue(app.buttons["piece.17"].exists)
      for index in 1...3 { XCTAssertTrue(app.buttons["seat.\(index)"].label.contains("Lv 7")) }
      home()
      tap("home.resume", in: app)
      XCTAssertTrue(prompt.waitForExistence(timeout: 12))
      XCTAssertTrue(app.buttons["piece.17"].exists)
      XCTAssertFalse(app.buttons["piece.0"].exists)
      home()
      XCTAssertEqual(element("home.rating", in: app).value as? String, before)
    }

    func testTheLevelPickerExposesItsControlsAtStandardAndMaximumTextSizes() throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      for (language, size) in [("en", "L"), ("ja", "AccessibilityXXXL")] {
        app.launchArguments = [
          "-scenario", "home-progress", "-skip-coach", "-reduce-motion",
          "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)",
        ]
        app.launch()
        let shortcut = app.buttons["home.practice"]
        let title = language == "ja" ? "練習対局" : "Practice"
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10))
        XCTAssertTrue(shortcut.isHittable)
        XCTAssertEqual(shortcut.label, title)
        shortcut.tap()
        let play = app.buttons["practice.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertTrue(play.isHittable)
        XCTAssertTrue(app.navigationBars[title].exists)
        let first = app.buttons["practice.level.1"]
        let last = app.buttons["practice.level.30"]
        let cancel = app.buttons["practice.cancel"]
        XCTAssertTrue(cancel.isHittable)
        if size == "AccessibilityXXXL" {
          captureScreen("practice-ja-large")
          for _ in 0..<6 where !last.exists || !last.isHittable {
            app.swipeUp()
          }
          captureScreen("practice-ja-large-end")
        } else {
          XCTAssertTrue(first.isHittable)
          try app.performAccessibilityAudit(for: [
            .sufficientElementDescription, .hitRegion, .textClipped,
          ])
        }
        XCTAssertTrue(last.isSelected)
        XCTAssertTrue(last.isHittable)
        XCTAssertTrue(play.isHittable)
        XCTAssertLessThan(last.frame.maxY, play.frame.minY)
        cancel.tap()
        XCTAssertTrue(app.buttons["home.play"].waitForExistence(timeout: 8))
      }
    }
  #else
    func testAnUnverifiedSimulatorReleaseHasOnlyTheOrdinaryGame() {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launch()
      let play = app.buttons["home.play"]
      XCTAssertTrue(play.waitForExistence(timeout: 15))
      let shortcut = app.buttons["home.practice"]
      XCTAssertFalse(shortcut.waitForExistence(timeout: 5))
      captureScreen("practice-en-release")
      play.tap()
      XCTAssertTrue(element("board", in: app).waitForExistence(timeout: 10))
      XCTAssertFalse(shortcut.exists)
    }
  #endif
}
