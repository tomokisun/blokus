import Foundation
import KadoAI
import Testing

struct LevelTests {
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
