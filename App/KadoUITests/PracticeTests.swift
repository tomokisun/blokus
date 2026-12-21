import XCTest

#if DEBUG
  extension PlayTests {
    func testEnglishPracticePreservesTheRatingAfterFinishingAndResigning() {
      checkPractice(in: "en")
    }

    func testJapanesePracticePreservesTheRatingAfterFinishingAndResigning() {
      checkPractice(in: "ja")
    }

    private func checkPractice(in language: String) {
      continueAfterFailure = false
      let app = XCUIApplication()
      let japanese = language == "ja"
      let title = japanese ? "練習対局" : "Practice"
      let capture = "practice-\(language)"
      app.launchArguments = [
        "-scenario", "home-progress", "-human-color", "red", "-skip-coach", "-fast",
        "-seed", "4256496035105980893", "-AppleLanguages", "(\(language))",
        "-AppleLocale", japanese ? "ja_JP" : "en_US",
      ]
      app.launch()
      let entry = app.buttons["home.practice"]
      XCTAssertTrue(entry.waitForExistence(timeout: 10))
      XCTAssertEqual(entry.label, title)
      let rating = element("home.rating", in: app)
      let before = rating.value as? String
      XCTAssertEqual(rating.label, japanese ? "レーティング" : "Rating")
      XCTAssertNotNil(before)
      let seats = [0, 1, 3]
      func opponents() -> [String] {
        seats.map { element("table.opponent.\($0)", in: app).label }
      }
      let original = opponents()
      captureScreen("\(capture)-home")
      entry.tap()
      let strongest = app.buttons["practice.level.30"]
      XCTAssertTrue(strongest.waitForExistence(timeout: 10))
      XCTAssertTrue(strongest.isSelected)
      XCTAssertTrue(strongest.isHittable)
      XCTAssertGreaterThanOrEqual(strongest.frame.height, 44)
      XCTAssertLessThan(strongest.frame.maxY, app.buttons["practice.play"].frame.minY)
      captureScreen("\(capture)-shared")
      tap("practice.level.1", in: app)
      XCTAssertTrue(app.buttons["practice.level.1"].isSelected)
      tap("practice.level.30", in: app)
      for seat in seats {
        XCTAssertEqual(app.buttons["practice.seat.\(seat)"].value as? String, "Lv 30")
      }
      tap("practice.level.6", in: app)
      tap("practice.play", in: app)
      let prompt = element("game.prompt", in: app)
      XCTAssertTrue(prompt.waitForExistence(timeout: 15))
      for seat in seats {
        XCTAssertTrue(app.buttons["seat.\(seat)"].label.contains("Lv 6"))
      }
      finishGame(app, from: 0, capture: capture)
      let badge = element("result.practice", in: app)
      XCTAssertTrue(badge.waitForExistence(timeout: 6))
      XCTAssertEqual(badge.label, title)
      XCTAssertFalse(element("result.rating", in: app).exists)
      captureScreen("\(capture)-result")
      tap("result.home", in: app)
      XCTAssertTrue(entry.waitForExistence(timeout: 10))
      XCTAssertEqual(rating.value as? String, before)
      XCTAssertEqual(opponents(), original)
      entry.tap()
      let bySeat = app.buttons[japanese ? "席ごと" : "By seat"]
      XCTAssertTrue(bySeat.waitForExistence(timeout: 8))
      bySeat.tap()
      for (seat, level) in [(1, 9), (3, 18), (0, 30)] {
        tap("practice.seat.\(seat)", in: app)
        tap("practice.level.\(level)", in: app)
        XCTAssertTrue(app.buttons["practice.seat.\(seat)"].isSelected)
        XCTAssertEqual(app.buttons["practice.seat.\(seat)"].value as? String, "Lv \(level)")
      }
      XCTAssertTrue(strongest.waitForExistence(timeout: 4))
      XCTAssertTrue(strongest.isSelected)
      captureScreen("\(capture)-individual")
      tap("practice.play", in: app)
      XCTAssertTrue(prompt.waitForExistence(timeout: 25))
      XCTAssertTrue(app.buttons["seat.0"].label.contains("Lv 30"))
      XCTAssertTrue(app.buttons["seat.1"].label.contains("Lv 9"))
      XCTAssertTrue(app.buttons["seat.2"].label.contains(japanese ? "あなた" : "You"))
      XCTAssertTrue(app.buttons["seat.3"].label.contains("Lv 18"))
      for id in [17, 20, 19] {
        tap("piece.\(id)", in: app)
        tap("piece.locate", in: app)
        tap("piece.confirm", in: app)
        XCTAssertTrue(prompt.waitForExistence(timeout: 22))
      }
      let red = app.buttons["seat.2"]
      XCTAssertTrue(red.waitForExistence(timeout: 5))
      XCTAssertTrue(red.isSelected)
      captureScreen("\(capture)-mixed")
      tap("game.menu", in: app)
      let resign = app.buttons[japanese ? "投了する" : "Resign"]
      XCTAssertTrue(resign.waitForExistence(timeout: 8))
      resign.tap()
      let accept = app.buttons["confirmation.accept"]
      XCTAssertTrue(accept.waitForExistence(timeout: 6))
      XCTAssertFalse(app.staticTexts["confirmation.body"].exists)
      captureScreen("\(capture)-confirm")
      accept.tap()
      XCTAssertTrue(badge.waitForExistence(timeout: 8))
      XCTAssertEqual(badge.label, title)
      XCTAssertFalse(element("result.rating", in: app).exists)
      XCTAssertFalse(element("result.notMeasured", in: app).exists)
      XCTAssertEqual(element("result.placement", in: app).label, japanese ? "投了" : "Resigned")
      captureScreen("\(capture)-resigned")
      tap("result.home", in: app)
      XCTAssertTrue(entry.waitForExistence(timeout: 6))
      XCTAssertEqual(rating.value as? String, before)
      XCTAssertEqual(opponents(), original)
      captureScreen("\(capture)-after")
    }
  }
#endif
