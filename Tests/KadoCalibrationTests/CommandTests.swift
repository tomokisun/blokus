import KadoAI
import KadoMatchmaking
import Testing

@testable import KadoCalibration

struct CommandTests {
  @Test func noArgumentsReproduceTheAnchoredCalibration() throws {
    let options = try RunOptions([])
    #expect(options.action == .calibrate)
    #expect(options.count == 64)
    #expect(options.seed == 20_261_218)
  }

  @Test(arguments: [
    ["rate"], ["validate", "4"], ["rate", "-2", "0"], ["tune", "0", "42"],
    ["test", "2", "50"], ["benchmark", "1", "-1"], ["calibrate", "1", "42", "extra"],
  ])
  func invalidInputsNeverStartAJob(_ arguments: [String]) {
    #expect(throws: CalibrationError.invalidArguments) { try RunOptions(arguments) }
  }

  @Test func generatedSwiftIncludesAllCalibratedLevelsAndTableOffsets() throws {
    let scale = try #require(LevelScale(ratings: Level.allCases.map(\.elo)))
    let offsets = Dictionary(uniqueKeysWithValues: TableMode.allCases.map { ($0, $0.offsets) })
    let output = Command.swiftSource(scale: scale, offsets: offsets)
    #expect(output.contains("static let calibrated = LevelScale("))
    for level in Level.allCases { #expect(output.contains("\(level.elo),")) }
    for mode in TableMode.allCases {
      let values = mode.offsets
      let call =
        "TableOffsets(rival: \(values.rival), firstOther: \(values.firstOther), secondOther: \(values.secondOther))"
      #expect(output.contains("case .\(mode.rawValue): \(call)"))
    }
  }
}
