import XCTest

@MainActor
final class PlayTests: XCTestCase {
  private func launch(reset: Bool, coaching: Bool = false, fast: Bool = true, neural: Bool = false)
    -> XCUIApplication
  {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-seed", "7039",
    ]
    if fast { app.launchArguments.append("-fast") }
    if neural { app.launchArguments.append("-neural-table") }
    if !coaching { app.launchArguments.append("-skip-coach") }
    if reset { app.launchArguments.append("-reset-state") }
    app.launch()
    return app
  }

  private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  private func tap(_ id: String, in app: XCUIApplication) {
    let control = element(id, in: app)
    XCTAssertTrue(control.exists || control.waitForExistence(timeout: 15), "Missing \(id)")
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

  func testDraggingAcrossAZoomedBoardRejectsAnIllegalDropAndAcceptsTheCorner() {
    let app = launch(reset: true)
    tap("home.play", in: app)
    let board = element("board", in: app)
    let piece = element("piece.0", in: app)
    XCTAssertTrue(piece.waitForExistence(timeout: 15))
    let center = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    piece.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
      forDuration: 0.15, thenDragTo: center)
    XCTAssertTrue(piece.exists)
    XCTAssertTrue(element("game.prompt", in: app).waitForExistence(timeout: 5))
    let corner = board.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.98))
    corner.doubleTap()
    piece.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
      forDuration: 0.18, thenDragTo: corner)
    XCTAssertTrue(piece.waitForNonExistence(timeout: 10))
    XCTAssertTrue(element("game.prompt", in: app).waitForExistence(timeout: 20))
  }

  func testASingleTapImmediatelyReplacesThePreviousDecisionInBothDirections() {
    let app = launch(reset: true)
    tap("home.play", in: app)
    tap("piece.0", in: app)
    let board = element("board", in: app)
    let legal = board.coordinate(withNormalizedOffset: .init(dx: 0.025, dy: 0.975))
    let illegal = board.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
    let confirm = element("piece.confirm", in: app)
    illegal.tap()
    XCTAssertTrue(confirm.exists)
    XCTAssertFalse(confirm.isEnabled)
    legal.tap()
    XCTAssertTrue(confirm.isEnabled)
    illegal.tap()
    XCTAssertFalse(confirm.isEnabled)
  }

  func testPinchThenPanPreservesTheVisibleCellUnderTheFinger() {
    let app = launch(reset: true)
    tap("home.play", in: app)
    tap("piece.0", in: app)
    let board = element("board", in: app)
    let viewport = board.frame
    board.pinch(withScale: 2.2, velocity: 1.5)
    XCTAssertEqual(board.frame, viewport)
    let lowerLeft = board.coordinate(withNormalizedOffset: .init(dx: 0.025, dy: 0.975))
    lowerLeft.tap()
    let confirm = element("piece.confirm", in: app)
    XCTAssertTrue(confirm.waitForExistence(timeout: 8))
    XCTAssertFalse(confirm.isEnabled)
    let start = board.coordinate(withNormalizedOffset: .init(dx: 0.18, dy: 0.82))
    let end = board.coordinate(withNormalizedOffset: .init(dx: 0.96, dy: 0.04))
    start.press(forDuration: 0.12, thenDragTo: end)
    lowerLeft.tap()
    let legal = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == true"), object: confirm)
    XCTAssertEqual(XCTWaiter().wait(for: [legal], timeout: 6), .completed)
    confirm.tap()
    XCTAssertTrue(element("game.prompt", in: app).waitForExistence(timeout: 15))
    XCTAssertFalse(element("piece.0", in: app).exists)
  }

  func testPreciseAdjustmentCanBeAbandonedBeforeConfirmingResignation() {
    let app = launch(reset: true)
    tap("home.play", in: app)
    tap("piece.7", in: app)
    tap("piece.locate", in: app)
    tap("piece.rotate", in: app)
    tap("piece.flip", in: app)
    tap("piece.adjust", in: app)
    app.buttons["Move right"].tap()
    let pad = element("piece.tray", in: app)
    XCTAssertGreaterThan(pad.frame.minY, element("board", in: app).frame.maxY)
    XCTAssertTrue(element("piece.confirm", in: app).exists)
    pad.tap()
    tap("piece.cancel", in: app)
    XCTAssertTrue(element("piece.7", in: app).exists)
    let confirmation = app.staticTexts["confirmation.title"]
    for action in ["Cancel", "Resign"] {
      tap("game.menu", in: app)
      let resign = app.buttons["Resign"]
      XCTAssertTrue(resign.waitForExistence(timeout: 8))
      resign.tap()
      XCTAssertTrue(confirmation.waitForExistence(timeout: 8), app.debugDescription)
      XCTAssertEqual(confirmation.label, "Resign this game?")
      if action == "Cancel" { captureScreen("evidence-resign") }
      app.buttons[action == "Cancel" ? "confirmation.cancel" : "confirmation.accept"].tap()
      XCTAssertTrue(confirmation.waitForNonExistence(timeout: 8))
      if action == "Cancel" { XCTAssertTrue(element("piece.7", in: app).exists) }
    }
    XCTAssertTrue(element("result.again", in: app).waitForExistence(timeout: 15))
    let reason = element("result.notMeasured", in: app)
    XCTAssertTrue(reason.exists)
    XCTAssertTrue(reason.label.contains("8 eligible moves"), reason.label)
    XCTAssertFalse(element("score.1", in: app).exists)
    captureScreen("evidence-resigned")
    tap("result.home", in: app)
    XCTAssertTrue(element("home.play", in: app).waitForExistence(timeout: 10))
  }

  func testSettingsPersistAndResetRequiresExplicitConfirmation() {
    let app = launch(reset: true)
    tap("home.play", in: app)
    tap("game.menu", in: app)
    app.buttons["Home"].tap()
    XCTAssertTrue(element("home.resume", in: app).waitForExistence(timeout: 12))
    tap("home.settings", in: app)
    let hints = app.switches["settings.hints"]
    XCTAssertTrue(hints.waitForExistence(timeout: 10))
    XCTAssertEqual(hints.value as? String, "1")
    hints.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.5)).tap()
    let disabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == '0'"), object: hints)
    XCTAssertEqual(XCTWaiter().wait(for: [disabled], timeout: 5), .completed)
    app.terminate()
    let restored = launch(reset: false)
    tap("home.settings", in: restored)
    let savedHints = restored.switches["settings.hints"]
    XCTAssertTrue(savedHints.waitForExistence(timeout: 10))
    XCTAssertEqual(savedHints.value as? String, "0")
    tap("settings.reset", in: restored)
    let question = restored.staticTexts["confirmation.title"]
    XCTAssertTrue(question.waitForExistence(timeout: 10))
    XCTAssertEqual(question.label, "Reset progress?")
    captureScreen("evidence-reset")
    restored.buttons["confirmation.cancel"].tap()
    tap("panel.done", in: restored)
    XCTAssertTrue(element("home.resume", in: restored).waitForExistence(timeout: 10))
    tap("home.settings", in: restored)
    tap("settings.reset", in: restored)
    XCTAssertTrue(question.waitForExistence(timeout: 10))
    restored.buttons["confirmation.accept"].tap()
    XCTAssertTrue(question.waitForNonExistence(timeout: 10))
    XCTAssertEqual(savedHints.value as? String, "0")
    tap("panel.done", in: restored)
    XCTAssertTrue(element("home.play", in: restored).waitForExistence(timeout: 10))
  }

  #if DEBUG
    func testANeuralTableKeepsItsSeatsAcrossHomeAndCompletesAtNormalSpeed() {
      playNeuralGame(fast: false)
    }

    func testANeuralTableKeepsItsSeatsAcrossHomeAndCompletesAtFastSpeed() {
      playNeuralGame(fast: true)
    }

    private func playNeuralGame(fast: Bool) {
      let app = launch(reset: true, fast: fast, neural: true)
      XCTAssertTrue(app.buttons["home.play"].waitForExistence(timeout: 15))
      openAndPlace(app)
      for (index, level) in [(1, 25), (2, 26), (3, 25)] {
        XCTAssertTrue(app.buttons["seat.\(index)"].label.contains("Lv \(level)"))
      }
      captureScreen("neural-opening")
      tap("game.menu", in: app)
      app.buttons["Home"].tap()
      tap("home.resume", in: app)
      XCTAssertFalse(app.buttons["piece.0"].exists)
      finishGame(app, from: 1)
      let rating = element("result.rating", in: app)
      XCTAssertEqual(rating.value as? String, "1/5")
      captureScreen("neural-result")
    }
  #endif

  func testFiveCompletedGamesRevealTheRatingAndKeepItAfterRelaunch() {
    var app = launch(reset: true, coaching: true)
    openAndPlace(app)
    app.terminate()
    app = launch(reset: false, coaching: true)
    tap("home.resume", in: app)
    for game in 1...5 {
      finishGame(app, from: game == 1 ? 1 : 0)
      let rating = element("result.rating", in: app)
      XCTAssertTrue(rating.waitForExistence(timeout: 10))
      if game < 5 {
        XCTAssertEqual(rating.value as? String, "\(game)/5")
      } else {
        XCTAssertEqual(rating.label, "Rating")
        XCTAssertTrue((rating.value as? String)?.contains("Rating change") == true)
      }
      captureScreen("complete-game-\(game)")
      if game < 5 {
        tap("result.again", in: app)
        XCTAssertTrue(element("piece.0", in: app).waitForExistence(timeout: 15))
      }
    }
    let rating = element("result.rating", in: app).value as? String
    tap("result.board", in: app)
    XCTAssertTrue(element("board.last", in: app).waitForExistence(timeout: 10))
    let board = element("board", in: app)
    board.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.6)).doubleTap()
    tap("board.results", in: app)
    XCTAssertEqual(element("result.rating", in: app).value as? String, rating)
    app.terminate()
    let restored = launch(reset: false)
    let receipt = element("result.rating", in: restored)
    XCTAssertTrue(receipt.waitForExistence(timeout: 15))
    XCTAssertEqual(receipt.value as? String, rating)
    tap("result.home", in: restored)
    XCTAssertEqual(element("home.rating", in: restored).value as? String, rating)
  }

  private func finishGame(_ app: XCUIApplication, from firstPiece: Int) {
    let prompt = element("game.prompt", in: app)
    let again = element("result.again", in: app)
    let skip = element("game.skip", in: app)
    var remaining = Array((firstPiece..<21).reversed())
    while !remaining.isEmpty {
      if !prompt.exists && !prompt.waitForExistence(timeout: 3) {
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
      var placed: Int?
      for index in remaining {
        let piece = element("piece.\(index)", in: app)
        if piece.value as? String == "No legal positions" { continue }
        piece.tap()
        let locate = element("piece.locate", in: app)
        XCTAssertTrue(locate.exists || locate.waitForExistence(timeout: 8))
        if !locate.isEnabled {
          tap("piece.cancel", in: app)
          continue
        }
        locate.tap()
        tap("piece.confirm", in: app)
        placed = index
        break
      }
      guard let placed else {
        XCTFail("No selectable piece during blue’s turn")
        return
      }
      remaining.removeAll { $0 == placed }
    }
    XCTAssertTrue(again.waitForExistence(timeout: 50))
    XCTAssertTrue(element("result.placement", in: app).exists)
    for seat in 0..<4 {
      XCTAssertTrue(element("score.\(seat)", in: app).exists)
    }
  }
}
