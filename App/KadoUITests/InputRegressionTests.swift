import XCTest

@MainActor
final class InputRegressionTests: XCTestCase {
  private let app = XCUIApplication()

  private func launch(_ arguments: [String], language: String = "en") {
    continueAfterFailure = false
    app.launchArguments =
      [
        "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
        "-seed", "714709", "-fast",
      ] + arguments
    app.launch()
  }

  private func element(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  @discardableResult
  private func displayed(_ identifier: String) -> XCUIElement {
    let control = element(identifier)
    XCTAssertTrue(control.exists || control.waitForExistence(timeout: 12), identifier)
    return control
  }

  private func tap(_ identifier: String) {
    displayed(identifier).tap()
  }

  private func cell(x: CGFloat, y: CGFloat) -> XCUICoordinate {
    displayed("board").coordinate(withNormalizedOffset: .init(dx: x / 20, dy: y / 20))
  }

  private func drop(_ piece: Int, x: CGFloat, y: CGFloat) {
    let tile = displayed("piece.\(piece)")
    let target = cell(x: x, y: y)
    let from = tile.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
    print("Drop", piece, target.screenPoint)
    from.press(forDuration: 0.15, thenDragTo: target, withVelocity: 290, thenHoldForDuration: 0.3)
    XCTAssertTrue(tile.waitForNonExistence(timeout: 6))
    displayed("game.prompt")
  }

  func testAStripSlideCannotCommitAndThreeDragsLeaveBothPreciseGuidesAvailable() {
    launch(["-reset-state"])
    tap("home.play")
    drop(10, x: 2.5, y: 19.5)
    drop(4, x: 7, y: 18.5)
    tap("piece.1")
    let board = displayed("board").frame
    let frame = displayed("piece.selected").frame
    let summary = displayed("seat.0").value as? String
    let end = app.coordinate(withNormalizedOffset: .zero)
      .withOffset(.init(dx: frame.midX, dy: board.maxY + 30))
    let start = end.withOffset(.init(dx: -40, dy: 0))
    print("Strip", board.maxY, frame, start.screenPoint, end.screenPoint)
    XCTAssertTrue(frame.contains(start.screenPoint))
    XCTAssertTrue(frame.contains(end.screenPoint))
    captureScreen("strip-before")
    start.press(forDuration: 0.12, thenDragTo: end, withVelocity: 110, thenHoldForDuration: 0.3)
    displayed("game.prompt")
    XCTAssertEqual(displayed("seat.0").value as? String, summary)
    XCTAssertTrue(element("piece.1").exists)
    captureScreen("strip-unchanged")
    app.terminate()
    launch([])
    tap("home.resume")
    displayed("game.prompt")
    XCTAssertEqual(displayed("seat.0").value as? String, summary)
    captureScreen("strip-restored")
    drop(1, x: 10, y: 19.5)
    tap("piece.0")
    XCTAssertTrue(app.staticTexts["Tap the board to preview"].waitForExistence(timeout: 6))
    captureScreen("drag-only-tap")
    cell(x: 9.5, y: 17.5).tap()
    let confirmationHint = app.staticTexts["piece.confirmHint"]
    XCTAssertTrue(confirmationHint.waitForExistence(timeout: 6))
    XCTAssertEqual(confirmationHint.label, "Choose “Place piece” to confirm.")
    captureScreen("drag-only-confirm")
    tap("piece.cancel")
    tap("game.menu")
    app.buttons["Resign"].tap()
    tap("confirmation.accept")
    tap("result.again")
    displayed("game.prompt")
    tap("piece.0")
    XCTAssertTrue(app.staticTexts["Tap the board to preview"].waitForExistence(timeout: 6))
    captureScreen("drag-only-again")
    cell(x: 0.5, y: 19.5).tap()
    tap("piece.confirm")
    displayed("game.prompt")
    tap("piece.1")
    XCTAssertTrue(app.staticTexts["Find a legal position"].waitForExistence(timeout: 6))
    captureScreen("locator-reminder")
  }

  func testTheCornerIsDirectlyDroppableAndTheGreenSeatOpensFirst() {
    launch(["-reset-state", "-skip-coach"])
    tap("home.play")
    drop(0, x: 0.5, y: 19.5)
    captureScreen("progress-one")
    tap("piece.1")
    tap("piece.locate")
    tap("piece.confirm")
    displayed("game.prompt")
    captureScreen("progress-three")
    let seat = displayed("seat.3")
    let before = seat.value as? String
    seat.tap()
    let selected = displayed("details.seat.3")
    XCTAssertTrue(selected.isSelected)
    XCTAssertTrue(selected.isHittable)
    XCTAssertEqual(selected.value as? String, before)
    XCTAssertLessThan(selected.frame.minY, displayed("details.seat.0").frame.minY)
    captureScreen("green-details")
  }

  func testInspectorReturnsEverySpokenCellAndCandidateNumberUnchanged() {
    launch(["-scenario", "midgame"])
    for (piece, count) in [(4, 1), (7, 2), (12, 1)] {
      tap("piece.\(piece)")
      for _ in 0..<count { tap("piece.locate") }
      let before = displayed("board").value as? String
      XCTAssertNotNil(before)
      captureScreen("inspect-\(piece)-before")
      tap("seat.0")
      app.buttons["Squares"].tap()
      let row = displayed("cell.row").label
      let column = displayed("cell.column").label
      captureScreen("inspect-\(piece)-cell")
      tap("cell.preview")
      let confirm = displayed("piece.confirm")
      XCTAssertTrue(confirm.isEnabled)
      XCTAssertEqual(displayed("board").value as? String, before)
      print("Inspector", piece, row, column, before ?? "")
      captureScreen("inspect-\(piece)-after")
      tap("piece.cancel")
    }
  }

  func testJapaneseNudgeDirectionsHaveJapaneseLabels() {
    launch(["-scenario", "precise"], language: "ja")
    tap("piece.adjust")
    for label in ["上へ", "左へ", "右へ", "下へ"] {
      let direction = app.buttons[label]
      XCTAssertTrue(direction.waitForExistence(timeout: 6), label)
      XCTAssertTrue(direction.isHittable)
    }
    XCTAssertFalse(app.buttons["Move left"].exists)
    print("Directions", app.buttons.allElementsBoundByIndex.map(\.label))
    captureScreen("ja-nudge")
    app.buttons["左へ"].tap()
    XCTAssertTrue(element("piece.confirm").exists)
  }
}
