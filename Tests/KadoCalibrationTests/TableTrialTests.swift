import KadoAI
import KadoMatchmaking
import Testing

@testable import KadoCalibration

struct TableTrialTests {
  @Test func ordinaryTrialsMeasureTheInstalledOpponentsAtEveryAnchor() throws {
    let scale = try #require(LevelScale(ratings: Level.allCases.map(\.elo)))
    for level in Level.allCases {
      for mode in TableMode.allCases {
        let trial = try TableTrial([mode.rawValue, String(level.rawValue), "8", "75"])
        let rating = Double(level.elo)
        #expect(trial.fixture.table == scale.table(at: rating, offsets: mode.offsets(at: rating)))
      }
    }
  }

  @Test func prospectiveLineupsCanBeTestedWithoutChangingTheApp() throws {
    let trial = try TableTrial(["normal", "29", "24", "78", "30", "29", "28"])
    #expect(trial.fixture.proxy.rawValue == 29)
    #expect(trial.fixture.table.rival.rawValue == 30)
    #expect(trial.fixture.table.firstOther.rawValue == 29)
    #expect(trial.fixture.table.secondOther.rawValue == 28)
  }

  @Test func shuffledTrialsRequireCompleteCyclesAndDefinedLevels() {
    #expect(throws: CalibrationError.self) { try TableTrial(["normal", "30", "6", "81"]) }
    #expect(throws: CalibrationError.self) { try TableTrial(["relief", "31", "8", "82"]) }
    #expect(throws: CalibrationError.self) {
      try TableTrial(["relief", "29", "8", "82", "30", "0", "29"])
    }
  }
}
