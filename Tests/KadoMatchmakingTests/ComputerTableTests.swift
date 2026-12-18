import Foundation
import KadoAI
import KadoRules
import Testing

@testable import KadoMatchmaking

struct ComputerTableTests {
  @Test func extendingTheLadderPreservesTheOriginalRatingsAndTunedTables() {
    #expect(
      Level.allCases.prefix(20).map(\.elo) == [
        800, 852, 914, 980, 1043, 1096, 1152, 1213, 1275, 1331,
        1396, 1460, 1517, 1575, 1628, 1683, 1744, 1815, 1904, 1991,
      ])
    #expect(Level.allCases[20..<24].map(\.elo) == [2049, 2113, 2174, 2245])
    #expect(Level.strongestSearch.rawValue == 24)
    #expect(Level.allCases[24..<26].map(\.elo) == [2307, 2357])
    #expect(Level.allCases.dropFirst(26).map(\.elo) == [2421, 2508])
    #expect(TableMode.normal.offsets == TableOffsets(rival: 135, yellow: -20, green: -105))
    #expect(TableMode.relief.offsets == TableOffsets(rival: 50, yellow: -80, green: -240))
    #expect(TableMode.welcome.offsets == TableOffsets(rival: -100, yellow: -190, green: -200))
  }

  @Test func eachSeatUsesItsNearestMeasuredLevelAndTiesFavorTheEasierOne() throws {
    let scale = try #require(LevelScale(ratings: Level.allCases.indices.map { 800 + $0 * 60 }))
    let offsets = TableOffsets(rival: 70, yellow: -90, green: -121)
    let table = scale.table(at: 1100, offsets: offsets)
    #expect(table[.blue] == nil)
    #expect(table.yellow.rawValue == 4)
    #expect(table[.red]?.rawValue == 7)
    #expect(table.green.rawValue == 4)
    #expect(table[ComputerTable.rivalSeat] == table.rival)
    #expect(scale.closest(to: -200) == .weakest)
    #expect(scale.closest(to: 4000) == .strongest)
    let data = try JSONEncoder().encode(table)
    #expect(try JSONDecoder().decode(ComputerTable.self, from: data) == table)
  }

  @Test func theGeneratedScaleIncreasesFromEightHundredAndReliefLowersTheTable() {
    #expect(Level.weakest.elo == 800)
    for (lower, higher) in zip(Level.allCases, Level.allCases.dropFirst()) {
      #expect(lower.elo < higher.elo)
    }
    let scale = LevelScale.calibrated
    for level in Level.allCases {
      let rating = Double(level.elo)
      let normal = scale.table(at: rating, offsets: TableMode.normal.offsets)
      let relief = scale.table(at: rating, offsets: TableMode.relief.offsets)
      #expect(normal.rival >= normal.yellow)
      #expect(normal.rival >= normal.green)
      #expect(normal.rival > level || level == .strongest)
      #expect(
        normal.yellow.elo + normal.red.elo + normal.green.elo > relief.yellow.elo + relief.red.elo
          + relief.green.elo)
    }
    let welcome = PlayerProfile().nextTable
    #expect(welcome.rival < PlayerProfile.startingLevel)
    #expect(welcome.yellow <= welcome.rival)
    #expect(welcome.green <= welcome.rival)
  }

  @Test func aSearchChampionCanDrawANeuralRivalWithoutChangingNearestSelection() {
    let scale = LevelScale.calibrated
    let rating = Double(Level.strongestSearch.elo)
    let normal = scale.table(at: rating, offsets: TableMode.normal.offsets)
    #expect(normal.rival.rawValue == 26)
    #expect(normal.rival.elo > Level.strongestSearch.elo)
    let relief = scale.table(at: rating, offsets: TableMode.relief.offsets)
    #expect(relief.rival.rawValue == 25)
  }

  @Test func eachNewStepIsAtLeastFortyEloAboveItsPredecessor() {
    let levels = Level.allCases.dropFirst(19)
    for (previous, next) in zip(levels, levels.dropFirst()) {
      #expect(next.elo - previous.elo >= 40)
    }
  }

  @Test func aWinningPlayerFacesAHigherRivalUntilReachingTheLastRating() {
    var profile = PlayerProfile()
    let win = Scores(blue: 20, yellow: -2, red: -5, green: -8)
    let ceiling = Double(Level.strongest.elo)
    for _ in 0..<150 where profile.rating < ceiling {
      let table = profile.nextTable
      if profile.tableMode == .normal {
        #expect(Double(table.rival.elo) > profile.rating)
      }
      profile.finish(win, against: table)
    }
    #expect(profile.rating >= ceiling)
    #expect(profile.nextTable.rival == .strongest)
  }

  @Test func incompleteUnanchoredOrNonIncreasingRatingsAreRejected() {
    #expect(LevelScale(ratings: [800, 900]) == nil)
    let count = Level.allCases.count
    #expect(LevelScale(ratings: Array(900..<(900 + count))) == nil)
    #expect(LevelScale(ratings: Array(repeating: 800, count: count)) == nil)
    #expect(LevelScale(ratings: Array(800..<(799 + count)) + [808]) == nil)
  }
}
