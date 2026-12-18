import XCTest

@MainActor
final class TouchSequenceTests: XCTestCase {
  private let app = XCUIApplication()

  private func launch(_ scene: String, arguments: [String] = []) {
    continueAfterFailure = false
    app.launchArguments =
      [
        "-scenario", scene, "-motion-trace", "-seed", "714709", "-AppleLanguages", "(en)",
        "-AppleLocale", "en_US",
      ] + arguments
    app.launch()
  }

  @discardableResult
  private func visible(_ identifier: String) -> XCUIElement {
    let element = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    XCTAssertTrue(element.exists || element.waitForExistence(timeout: 12), identifier)
    return element
  }

  private func drag(_ piece: Int, toColumn x: CGFloat, row y: CGFloat) {
    let point = visible("board").coordinate(withNormalizedOffset: .init(dx: x / 20, dy: y / 20))
    let source = visible("piece.\(piece)").coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
    source.press(forDuration: 0.18, thenDragTo: point, withVelocity: 250, thenHoldForDuration: 0.36)
  }

  func testARejectedDropReturnsToTheSameSlotAndTwoAssistedDropsMakeCornerContact() {
    launch("home")
    visible("home.play").tap()
    let opening = visible("seat.0").value as? String
    drag(7, toColumn: 13, row: 1.2)
    visible("game.prompt")
    XCTAssertTrue(visible("piece.7").isHittable)
    XCTAssertEqual(visible("seat.0").value as? String, opening)
    drag(10, toColumn: 3.5, row: 19.5)
    XCTAssertTrue(app.buttons["piece.10"].waitForNonExistence(timeout: 5))
    visible("game.prompt")
    drag(4, toColumn: 7.8, row: 18.5)
    XCTAssertTrue(app.buttons["piece.4"].waitForNonExistence(timeout: 5))
    visible("game.prompt")
    let value = visible("seat.0").value as? String
    XCTAssertTrue(value?.contains("19 pieces left") == true, value ?? "")
  }

  func testTurningAndMirroringAProposedMoveDoesNotConsumeThePiece() {
    launch("midgame")
    let board = visible("board")
    let before = visible("seat.0").value as? String
    visible("piece.7").tap()
    visible("piece.locate").tap()
    let first = board.value as? String
    visible("piece.rotate").tap()
    let turned = board.value as? String
    XCTAssertNotEqual(first, turned)
    visible("piece.flip").tap()
    XCTAssertNotEqual(board.value as? String, turned)
    visible("piece.cancel").tap()
    XCTAssertTrue(visible("piece.7").isHittable)
    XCTAssertEqual(visible("seat.0").value as? String, before)
    let middle = board.coordinate(withNormalizedOffset: .init(dx: 0.42, dy: 0.55))
    middle.doubleTap()
    let enlarged = board.value as? String
    XCTAssertTrue(enlarged?.contains("250%") == true, enlarged ?? "")
    middle.doubleTap()
    XCTAssertNotEqual(enlarged, board.value as? String)
    XCTAssertTrue(visible("game.prompt").isHittable)
  }

  func testTheLastLegalDropLocksTheSeatAndOffersToFinishTheRemainingTurns() {
    launch("before-pass")
    visible("piece.confirm").tap()
    visible("game.exit")
    XCTAssertFalse(app.buttons["piece.confirm"].exists)
    visible("game.skip").tap()
    visible("result.again")
    visible("score.0")
  }

  func testChangingHapticStrengthAndCancellingResignationKeepsTheGamePlayable() {
    launch("home")
    visible("home.help").tap()
    visible("panel.done").tap()
    visible("home.settings").tap()
    let hints = visible("settings.hints")
    hints.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.5)).tap()
    let picker = visible("settings.haptics")
    picker.tap()
    visible("Subtle").tap()
    XCTAssertTrue(picker.label.contains("Subtle") || picker.value as? String == "Subtle")
    visible("panel.done").tap()
    visible("home.play").tap()
    visible("game.menu").tap()
    visible("Resign").tap()
    visible("confirmation.cancel").tap()
    visible("game.prompt")
    XCTAssertTrue(visible("piece.0").isHittable)
  }
}
