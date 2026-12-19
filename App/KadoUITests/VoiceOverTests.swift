#if targetEnvironment(simulator)
  import XCTest

  @MainActor
  final class VoiceOverTests: XCTestCase {
    func testVoiceOverReadsTheExactPlanAndNeverOffersEarlyConfirmation() async throws {
      let voice = XCUIDevice.shared.voiceOverService
      let wasRunning = voice.isEnabled
      defer {
        if !wasRunning, voice.isEnabled { XCTAssertNoThrow(try voice.disable()) }
      }
      if !wasRunning { try voice.enable() }
      let app = XCUIApplication()
      app.launchArguments = [
        "-scenario", "planned", "-seed", "714709", "-AppleLanguages", "(en)", "-AppleLocale",
        "en_US",
      ]
      app.launch()
      XCTAssertTrue(app.buttons["plan.hurry"].waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["piece.confirm"].exists)
      try await Task.sleep(for: .milliseconds(500))
      var spoken = [String]()
      for index in 0..<20 {
        let output = try index == 0 ? voice.currentSpeech() : voice.moveForward()
        spoken.append(output.utterance)
        if output.utterance.contains("Flip horizontally") { break }
      }
      XCTAssertTrue(spoken.contains { $0.contains("Planned") && $0.contains("Row 1, column 12") })
      XCTAssertEqual(
        spoken.filter { $0.contains("Planned") }.count, 1, spoken.joined(separator: "\n"))
      XCTAssertTrue(spoken.contains { $0.contains("Speed up this round") })
      XCTAssertTrue(spoken.contains { $0.contains("Rotate right") })
      XCTAssertTrue(spoken.contains { $0.contains("Flip horizontally") })
      XCTAssertFalse(spoken.contains { $0.contains("Place piece") || $0.contains("Clock") })
    }
  }
#endif
