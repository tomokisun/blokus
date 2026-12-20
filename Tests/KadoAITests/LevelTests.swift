import Foundation
import Testing

@testable import KadoAI

struct LevelTests {
  @Test func theNeuralLevelsUseTheirMeasuredSearchProfiles() {
    #expect(Level.allCases.prefix(24).allSatisfy { $0.neuralLevel == nil })
    #expect(Level(rawValue: 25)?.neuralLevel == .preset(.immediate16))
    #expect(Level(rawValue: 26)?.neuralLevel == .preset(.reply16))
    #expect(Level.allCases.prefix(26).allSatisfy { !$0.isLongThink })
    #expect(Level(rawValue: 27)?.neuralLevel == .tree(.compactTree))
    #expect(Level(rawValue: 28)?.neuralLevel == .tree(.guidedTree, weights: .refined))
    #expect(Level(rawValue: 29)?.neuralLevel == .placement(.standard))
    #expect(Level(rawValue: 30)?.neuralLevel == .placement(.extended(opening: .leader)))
    #expect(Level.allCases.filter(\.requiresSpatialModel).map(\.rawValue) == [29, 30])
    #expect(Level.strongest.rawValue == 30)
    #expect(Level.allCases.dropFirst(26).allSatisfy { $0.isLongThink })
  }

  @Test func everyLevelRoundTripsAsItsDisplayedNumber() throws {
    #expect(Level.allCases.map(\.rawValue) == Array(1...Level.strongest.rawValue))
    for level in Level.allCases {
      let data = try JSONEncoder().encode(level)
      #expect(String(decoding: data, as: UTF8.self) == String(level.rawValue))
      #expect(try JSONDecoder().decode(Level.self, from: data) == level)
    }
  }

  @Test(arguments: [-1, 0, Level.strongest.rawValue + 1, 100])
  func invalidLevelsAreRejectedEvenInSaves(_ value: Int) {
    #expect(Level(rawValue: value) == nil)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Level.self, from: Data(String(value).utf8))
    }
  }
}
