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

  @Test func onlyShuffledTablesAboveLevelTwentySevenUseTheUpperLineups() {
    for level in Level.allCases {
      for mode in TableMode.allCases where mode == .welcome || level.rawValue <= 27 {
        #expect(mode.offsets(at: Double(level.elo)) == mode.offsets)
      }
    }
  }

  @Test func theInstalledLineupsMatchTheSelectedOpponentsAtLevels28To30() {
    func opponents(_ mode: TableMode, at rating: Double) -> [Int] {
      let selected = LevelScale.calibrated.table(at: rating, offsets: mode.offsets(at: rating))
      return [selected.rival, selected.firstOther, selected.secondOther].map(\.rawValue)
    }
    #expect(opponents(.normal, at: 2508) == [29, 28, 24])
    #expect(opponents(.normal, at: 2564) == [30, 28, 26])
    #expect(opponents(.normal, at: 2630) == [30, 30, 28])
    #expect(opponents(.relief, at: 2508) == [28, 26, 26])
    #expect(opponents(.relief, at: 2564) == [29, 27, 26])
    #expect(opponents(.relief, at: 2630) == [30, 28, 28])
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
      #expect(actual.rival >= actual.firstOther && actual.rival >= actual.secondOther)
      #expect(actual.rival >= previous.rival)
      #expect(actual.firstOther >= previous.firstOther)
      #expect(actual.secondOther >= previous.secondOther)
      #expect(Double(actual.rival.elo) > rating || rating == Double(ceiling))
      previous = actual
    }
    #expect(previous.rival == .strongest)
    let beyond = try profile(at: Double(ceiling) + 150).nextTable
    #expect(beyond == previous)
  }

  @Test func theNormalTableAlwaysOffersATougherRivalBelowTheCapAndReliefNeverRaisesItsLevel() throws
  {
    for rating in Level.strongestSearch.elo...Level.strongest.elo {
      let elo = Double(rating)
      let normal = try profile(at: elo).nextTable
      let relief = LevelScale.calibrated.table(at: elo, offsets: TableMode.relief.offsets(at: elo))
      #expect(relief.rival <= normal.rival)
      #expect(relief.rival >= relief.firstOther)
      #expect(relief.rival >= relief.secondOther)
      #expect(normal.rival.elo > rating || normal.rival == .strongest)
    }
  }

  @Test func neitherShuffledLineupCanGetWeakerAsAPlayerClimbsBetweenAnchors() {
    let scale = LevelScale.calibrated
    for mode in [TableMode.normal, .relief] {
      let start = Double(Level(rawValue: 27)!.elo)
      let end = Double(Level.strongest.elo)
      var last = scale.table(at: start, offsets: mode.offsets)
      for rating in stride(from: start, through: end, by: 0.125) {
        let table = scale.table(at: rating, offsets: mode.offsets(at: rating))
        #expect(table.rival >= last.rival)
        #expect(table.firstOther >= last.firstOther)
        #expect(table.secondOther >= last.secondOther)
        #expect(table.rival >= table.firstOther && table.firstOther >= table.secondOther)
        last = table
      }
    }
  }

  @Test func normalRivalsStayAheadEvenJustBelowAnAnchorOrTheCeiling() {
    let scale = LevelScale.calibrated
    for level in Level.allCases {
      let anchor = Double(level.elo)
      for rating in [anchor.nextDown, anchor, anchor.nextUp] {
        let result = scale.table(at: rating, offsets: TableMode.normal.offsets(at: rating))
        if rating < Double(Level.strongest.elo) {
          #expect(Double(result.rival.elo) > rating)
        } else {
          #expect(result.rival == .strongest)
        }
      }
    }
  }

  @Test func reliefAtTheCeilingLeavesJustOneMaximumOpponent() {
    for rating in [Double(Level.strongest.elo), 3000, 10000] {
      let normal = LevelScale.calibrated.table(
        at: rating, offsets: TableMode.normal.offsets(at: rating))
      let relief = LevelScale.calibrated.table(
        at: rating, offsets: TableMode.relief.offsets(at: rating))
      #expect(normal.rival == .strongest)
      #expect(normal.firstOther == .strongest)
      #expect(normal.secondOther.rawValue == 28)
      #expect(!normal.uniqueLeader)
      #expect(relief.uniqueLeader)
      #expect(relief.rival == .strongest)
      #expect(relief.firstOther.rawValue == 28)
      #expect(relief.secondOther.rawValue == 28)
    }
  }

  @Test func aLevelTwentyFiveHumanCanMeetAnotherNeuralPlayerInAnySeat() throws {
    let player = try profile(at: 2307)
    for human in Player.allCases {
      let table = player.nextTable.assigning(Seating(human: human))
      #expect(table[human] == nil)
      #expect(table.rival.rawValue == 27)
      #expect(table.firstOther.rawValue == 24)
      #expect(table.secondOther.rawValue == 22)
    }
  }
}
