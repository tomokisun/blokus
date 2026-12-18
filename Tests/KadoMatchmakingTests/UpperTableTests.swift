import Foundation
import KadoAI
import KadoRules
import Testing

@testable import KadoMatchmaking

struct UpperTableTests {
  private func profile(at rating: Double) throws -> PlayerProfile {
    let json = """
      {"rating":\(rating),"placements":{"first":2,"second":2,"third":1,"fourth":0},
       "consecutiveFourths":0}
      """
    return try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
  }

  #if DEBUG
    @Test func theLongThinkFixtureOnlyOverridesTheThreeComputerSeats() {
      let table = ComputerTable.longThinkTable
      #expect(table[.blue] == nil)
      for seat in Player.allCases where seat != .blue {
        #expect(table[seat] == .strongest)
        #expect(table[seat]?.isLongThink == true)
      }
    }
  #endif

  @Test func allOriginalTuningPointsAndEveryWelcomeAndReliefOffsetAreUnchanged() {
    for level in Level.allCases {
      for mode in TableMode.allCases where mode != .normal || level <= .strongestSearch {
        #expect(mode.offsets(at: Double(level.elo)) == mode.offsets)
      }
    }
  }

  @Test func theUpperBandChangesGraduallyAndEverySeatStillUsesItsNearestLevel() throws {
    let start = Level.strongestSearch.elo
    let ceiling = Level.strongest.elo
    var previous = try profile(at: Double(start)).nextTable
    for halfStep in (start * 2)...(ceiling * 2) {
      let rating = Double(halfStep) / 2
      let offsets = TableMode.normal.offsets(at: rating)
      let actual = try profile(at: rating).nextTable
      let expected = LevelScale.calibrated.table(at: rating, offsets: offsets)
      #expect(expected == actual)
      #expect(actual.rival >= actual.yellow && actual.rival >= actual.green)
      #expect(actual.rival >= previous.rival)
      #expect(actual.yellow >= previous.yellow)
      #expect(actual.green >= previous.green)
      #expect(Double(actual.rival.elo) > rating || rating == Double(ceiling))
      previous = actual
    }
    #expect(previous.red == .strongest)
    let beyond = try profile(at: Double(ceiling) + 150).nextTable
    #expect(beyond == previous)
  }

  @Test func theMeasuredUpperTablesReachTheRightSeatsWithoutChangingRelief() throws {
    let samples = [
      (25, [26, 27, 25]),
      (26, [26, 28, 26]),
      (27, [27, 28, 28]),
      (28, [27, 28, 28]),
    ]
    for (proxy, expected) in samples {
      let rating = Double(try #require(Level(rawValue: proxy)).elo)
      let table = try profile(at: rating).nextTable
      #expect([table.yellow, table.red, table.green].map(\.rawValue) == expected)
      #expect(TableMode.relief.offsets(at: rating) == TableMode.relief.offsets)
    }
  }

  @Test func aStrongPlayersRivalReachesTheNewCeilingBeforeTheyDo() throws {
    let top = Double(Level.strongest.elo)
    let below = try profile(at: top - 1).nextTable
    #expect(below.rival == .strongest)
    let level25 = try profile(at: 2307).nextTable
    #expect(level25.yellow.rawValue == 26)
    #expect(level25.green.rawValue == 25)
    #expect(level25.red.rawValue == 27)
  }
}
