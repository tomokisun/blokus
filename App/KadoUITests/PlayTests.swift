import XCTest

@MainActor
final class PlayTests: XCTestCase {
  private func launch(reset: Bool) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-skip-coach", "-fast", "-seed", "7039",
    ]
    if reset { app.launchArguments.append("-reset-state") }
    app.launch()
    return app
  }

  private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  private func tap(_ id: String, in app: XCUIApplication) {
    let control = element(id, in: app)
    XCTAssertTrue(control.waitForExistence(timeout: 15), "Missing \(id)")
    control.tap()
  }

  private func openAndPlace(_ app: XCUIApplication) {
    tap("home.play", in: app)
    tap("piece.0", in: app)
    let board = element("board", in: app)
    XCTAssertTrue(board.waitForExistence(timeout: 10))
    board.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.975)).tap()
    tap("piece.confirm", in: app)
    XCTAssertTrue(element("game.prompt", in: app).waitForExistence(timeout: 30))
    for index in 0..<4 {
      let seat = element("seat.\(index)", in: app)
      XCTAssertTrue(
        (seat.value as? String)?.contains("20 pieces left") == true, seat.debugDescription)
    }
    XCTAssertFalse(element("piece.0", in: app).exists)
  }

  func testFreshGameAcceptsAPrecisePlacementAndRestoresAllThreeReplies() {
    let app = launch(reset: true)
    openAndPlace(app)
    app.terminate()
    let restored = launch(reset: false)
    tap("home.resume", in: restored)
    XCTAssertTrue(element("game.prompt", in: restored).waitForExistence(timeout: 15))
    XCTAssertFalse(element("piece.0", in: restored).exists)
    for index in 0..<4 {
      let seat = element("seat.\(index)", in: restored)
      XCTAssertTrue((seat.value as? String)?.contains("20 pieces left") == true)
    }
  }

  func testPlayUntilTheFinalStandingsAndStartAgain() {
    let app = launch(reset: true)
    openAndPlace(app)
    let prompt = element("game.prompt", in: app)
    let again = element("result.again", in: app)
    let skip = element("game.skip", in: app)
    for _ in 0..<20 {
      if !prompt.waitForExistence(timeout: 3) {
        if again.exists { break }
        if skip.exists {
          skip.tap()
          break
        }
        if !prompt.waitForExistence(timeout: 20) {
          if skip.exists { skip.tap() }
          break
        }
      }
      let choices = (1..<21).reversed().map { element("piece.\($0)", in: app) }
      var committed = false
      for piece in choices where piece.exists && piece.isEnabled {
        if piece.value as? String == "No legal positions" { continue }
        piece.tap()
        let locate = element("piece.locate", in: app)
        XCTAssertTrue(locate.waitForExistence(timeout: 8))
        if !locate.isEnabled {
          tap("piece.cancel", in: app)
          continue
        }
        locate.tap()
        tap("piece.confirm", in: app)
        committed = true
        break
      }
      XCTAssertTrue(committed)
    }
    XCTAssertTrue(again.waitForExistence(timeout: 50))
    XCTAssertTrue(element("result.placement", in: app).exists)
    again.tap()
    XCTAssertTrue(element("piece.0", in: app).waitForExistence(timeout: 10))
    XCTAssertTrue(element("game.prompt", in: app).exists)
  }
}
