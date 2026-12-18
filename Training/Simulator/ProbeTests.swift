import XCTest

extension PlayTests {
  private func startProbe() -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-scenario", "resume", "-long-think-table", "-skip-coach", "-fast",
    ]
    app.launch()
    XCTAssertTrue(element("probe.ready", in: app).waitForExistence(timeout: 15))
    tap("home.resume", in: app)
    return app
  }

  func testLongThinkReportsAndCommitsThreeMoves() {
    let app = startProbe()
    let periodWithoutAccessibilityQueries = 16.0
    Thread.sleep(forTimeInterval: periodWithoutAccessibilityQueries)
    let completed = element("probe.complete", in: app)
    XCTAssertTrue(completed.waitForExistence(timeout: 38), app.debugDescription)
    let measurements = completed.value as? String ?? ""
    print("TURN_PROBE \(measurements)")
    XCTAssertEqual(measurements.components(separatedBy: "fallback=false").count, 4)
    XCTAssertFalse(measurements.contains("snapshots=0"))
    XCTAssertFalse(measurements.contains("inputs=0"))
    XCTAssertTrue(element("game.prompt", in: app).waitForExistence(timeout: 6))
    captureScreen("after-three-moves")
  }

  func testTheGameMenuRespondsDuringALiveSearch() {
    let app = startProbe()
    let live = element("probe.live", in: app)
    let deadline = ContinuousClock.now + .seconds(8)
    while !live.exists, ContinuousClock.now < deadline {}
    XCTAssertTrue(live.exists, app.debugDescription)
    let menu = element("game.menu", in: app)
    XCTAssertTrue(menu.isHittable)
    print("TURN_PROBE before tap \(live.label)")
    let start = ContinuousClock.now
    menu.tap()
    let home = app.buttons["Home"]
    XCTAssertTrue(home.exists || home.waitForExistence(timeout: 3))
    print("TURN_PROBE menu \(start.duration(to: .now))")
    captureScreen("menu-during-search")
    home.tap()
    XCTAssertTrue(element("home.resume", in: app).waitForExistence(timeout: 8))
  }
}
