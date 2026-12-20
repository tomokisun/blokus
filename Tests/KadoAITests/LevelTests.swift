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
    #expect(Level(rawValue: 30)?.neuralLevel == .placement(.extended(opening: .d1)))
    #expect(Level.allCases.filter(\.requiresSpatialModel).map(\.rawValue) == [29, 30])
    #expect(Level.strongest.rawValue == 30)
    #expect(Level.allCases.dropFirst(26).allSatisfy { $0.isLongThink })
  }

  @Test func onlyTheFirstMoveProfileUsesTheArenaStreamForItsDecisionSeeds() {
    let game: UInt64 = 4_256_496_035_105_980_893
    let seeds: [UInt64] = [
      14_197_815_058_481_478_598, 7_626_006_375_850_518_923, 11_984_067_977_247_912_696,
      4_617_384_830_547_560_047, 13_678_371_887_789_393_786,
    ]
    for (ply, expected) in seeds.enumerated() {
      #expect(Level.strongest.decisionSeed(gameSeed: game, afterPlacements: ply) == expected)
      for level in Level.allCases.dropLast() {
        #expect(level.decisionSeed(gameSeed: game, afterPlacements: ply) == game &+ UInt64(ply))
      }
    }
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
