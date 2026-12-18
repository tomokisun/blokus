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

  @Test func onlyTheFinalIntervalOfShuffledTablesUsesCeilingTargets() {
    for level in Level.allCases {
      for mode in TableMode.allCases where mode == .welcome || level < .strongest {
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

  @Test func reliefAtTheCeilingLeavesJustOneMaximumOpponent() {
    for rating in [Double(Level.strongest.elo), 3000, 10000] {
      let normal = LevelScale.calibrated.table(
        at: rating, offsets: TableMode.normal.offsets(at: rating))
      let relief = LevelScale.calibrated.table(
        at: rating, offsets: TableMode.relief.offsets(at: rating))
      #expect(normal.rival == .strongest)
      #expect(normal.firstOther == .strongest)
      #expect(normal.secondOther.rawValue == 27)
      #expect(!normal.uniqueLeader)
      #expect(relief.uniqueLeader)
      #expect(relief.rival == .strongest)
      #expect(relief.firstOther.rawValue == 26)
      #expect(relief.secondOther.rawValue == 26)
    }
  }

  @Test func aLevelTwentyFiveHumanCanMeetAnotherNeuralPlayerInAnySeat() throws {
    let player = try profile(at: 2307)
    for human in Player.allCases {
      let table = player.nextTable.assigning(Seating(human: human))
      #expect(table[human] == nil)
      #expect(table.rival.rawValue == 26)
      #expect(table.firstOther.rawValue == 25)
      #expect(table.secondOther.rawValue == 22)
    }
  }
}
