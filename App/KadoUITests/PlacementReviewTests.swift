import XCTest

@MainActor
final class PlacementReviewTests: XCTestCase {
  private func launch(_ scenario: String) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-scenario", scenario, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["piece.0"].waitForExistence(timeout: 12))
    return app
  }

  func testOpeningDistinguishesAnImpossibleShapeFromOneThatNeedsTurning() {
    let app = launch("opening")
    app.buttons["piece.18"].tap()
    let reason = app.staticTexts["piece.reason"]
    XCTAssertEqual(reason.label, "This piece can’t start the game")
    XCTAssertFalse(app.buttons["piece.locate"].isEnabled)
    app.buttons["piece.6"].tap()
    XCTAssertEqual(reason.label, "Rotate this piece to make it fit")
    app.descendants(matching: .any)["board"].tap()
    XCTAssertFalse(reason.exists)
    XCTAssertTrue(app.staticTexts["piece.invalid"].exists)
    XCTAssertTrue(app.buttons["piece.locate"].isEnabled)
    app.buttons["piece.locate"].tap()
    XCTAssertTrue(app.buttons["piece.confirm"].isEnabled)
  }

  func testOverlappingAnyPlayerBlocksConfirmationAndPinchingAwayRequiresASeparateReveal() {
    let app = launch("midgame")
    let board = app.descendants(matching: .any).matching(identifier: "board").firstMatch
    let confirm = app.buttons["piece.confirm"]
    app.buttons["piece.0"].tap()
    for (player, row, column) in [
      ("blue", 6, 5), ("yellow", 4, 4), ("red", 9, 10), ("green", 14, 16),
    ] {
      board.coordinate(
        withNormalizedOffset: .init(
          dx: (CGFloat(column) + 0.5) / 20, dy: (CGFloat(row) + 0.5) / 20)
      ).tap()
      XCTAssertFalse(confirm.isEnabled)
      if player == "blue" {
        XCTAssertEqual(app.staticTexts["piece.invalid"].label, "Can’t place here")
        XCTAssertFalse(app.staticTexts["piece.reason"].exists)
      } else {
        XCTAssertEqual(app.staticTexts["piece.reason"].label, "Overlaps another piece")
      }
      captureScreen("overlap-" + player)
    }
    board.coordinate(withNormalizedOffset: .init(dx: 0.225, dy: 0.525)).tap()
    XCTAssertTrue(confirm.isEnabled)
    board.pinch(withScale: 2.5, velocity: 2)
    let reveal = app.buttons["piece.reveal"]
    XCTAssertTrue(reveal.waitForExistence(timeout: 5))
    XCTAssertFalse(confirm.exists)
    reveal.tap()
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    XCTAssertTrue(confirm.isEnabled)
    XCTAssertTrue(app.buttons["piece.0"].exists)
    app.buttons["piece.adjust"].tap()
    captureScreen("zoomed-adjustment")
    app.buttons["Move right"].tap()
    XCTAssertFalse(confirm.isEnabled)
    XCTAssertFalse(app.staticTexts["piece.reason"].exists)
    XCTAssertTrue(app.staticTexts["piece.invalid"].exists)
    captureScreen("zoomed-adjustment-invalid")
  }

  func testRepeatedLocatorTapsPreferTheRotatedFacingAndReachDistinctCandidates() {
    let app = launch("midgame")
    app.buttons["piece.7"].tap()
    app.buttons["piece.rotate"].tap()
    app.buttons["piece.rotate"].tap()
    let facing = app.buttons["piece.selected"].value as? String
    let board = app.descendants(matching: .any).matching(identifier: "board").firstMatch
    var positions: Set<String> = []
    for _ in 0..<3 {
      app.buttons["piece.locate"].tap()
      XCTAssertEqual(app.buttons["piece.selected"].value as? String, facing)
      XCTAssertTrue(app.buttons["piece.confirm"].isEnabled)
      let value = board.value as? String ?? ""
      XCTAssertTrue(value.contains("of 61"))
      positions.insert(value)
    }
    XCTAssertEqual(positions.count, 3)
  }
}
