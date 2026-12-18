import Foundation
import KadoAI
import KadoRules
import Testing

@testable import KadoMatchmaking

struct PlayerProfileTests {
  private let win = Scores(blue: 15, yellow: -4, red: -5, green: -8)
  private let loss = Scores(blue: -12, yellow: -4, red: -5, green: -8)

  @Test func theFirstGameStartsAtLevelFourEloAndUsesTheWelcomeTableOnce() throws {
    var profile = PlayerProfile()
    let level = try #require(Level(rawValue: 4))
    #expect(profile.rating == Double(level.elo))
    #expect(profile.gamesPlayed == 0)
    #expect(profile.tableMode == .welcome)
    checkTable(profile, mode: .welcome)
    let result = profile.finish(win, against: profile.nextTable)
    #expect(result.placement == .first)
    #expect(result.delta > 0)
    #expect(profile.tableMode == .normal)
    #expect(profile.placements.first == 1)
    checkTable(profile, mode: .normal)
  }

  @Test func threePairwiseResidualsAreAveragedAndKHalvesOnlyAfterFiveGames() throws {
    let same = try #require(Level(rawValue: 4))
    let table = ComputerTable(firstOther: same, rival: same, secondOther: same)
    var profile = PlayerProfile()
    let split = Scores(blue: -7, yellow: -3, red: -7, green: -11)
    for _ in 0..<4 {
      let result = profile.finish(split, against: table)
      #expect(result.placement == .second)
      #expect(result.delta == 0)
    }
    let fifth = profile.finish(win, against: table)
    #expect(fifth.delta == 32)
    let expected = 1 / (1 + pow(10.0, -32.0 / 400))
    let sixth = profile.finish(loss, against: table)
    #expect(abs(sixth.delta + 32 * expected) < 1e-10)
    #expect(profile.gamesPlayed == 6)
    #expect(profile.placements.second == 4)
    #expect(profile.placements.first == 1)
    #expect(profile.placements.fourth == 1)
  }

  @Test func aTieAgainstOneSeatAwardsHalfAndAllExpectationsUseThePregameRating() {
    var profile = PlayerProfile()
    let before = profile.rating
    let table = ComputerTable(firstOther: .strongest, rival: .weakest, secondOther: .weakest)
    let expected = [table.firstOther, table.rival, table.secondOther].map {
      1 / (1 + pow(10.0, (Double($0.elo) - before) / 400))
    }
    let change = profile.finish(Scores(blue: -5, yellow: -5, red: -8, green: -6), against: table)
    #expect(abs(change.delta - 64 * (2.5 - expected.reduce(0, +)) / 3) < 1e-10)
    #expect(change.placement == .first)
    #expect(change.previous == before)
    #expect(change.current == profile.rating)
  }

  @Test func twoConsecutiveFourthsEnableReliefAndAWinRestoresNormalPlay() throws {
    var profile = PlayerProfile()
    profile.finish(loss, against: profile.nextTable)
    #expect(profile.consecutiveFourths == 1)
    checkTable(profile, mode: .normal)
    profile.finish(loss, against: profile.nextTable)
    #expect(profile.consecutiveFourths == 2)
    checkTable(profile, mode: .relief)
    let saved = try JSONEncoder().encode(profile)
    #expect(try JSONDecoder().decode(PlayerProfile.self, from: saved) == profile)
    profile.resign(against: profile.nextTable)
    #expect(profile.consecutiveFourths == 3)
    checkTable(profile, mode: .relief)
    profile.finish(win, against: profile.nextTable)
    #expect(profile.consecutiveFourths == 0)
    #expect(profile.gamesPlayed == 4)
    checkTable(profile, mode: .normal)
  }

  @Test func resigningOncePreservesTheWelcomeTableAndTwiceSwitchesToRelief() {
    var profile = PlayerProfile()
    let welcome = profile.nextTable
    let start = profile.ratingEstimate
    let first = profile.resign(against: welcome)
    #expect(first.delta == 0)
    #expect(profile.nextTable == welcome)
    #expect(profile.tableMode == .welcome)
    profile.resign(against: profile.nextTable)
    #expect(profile.tableMode == .relief)
    #expect(profile.ratingEstimate == start)
    #expect(profile.consecutiveFourths == 2)
    #expect(profile.measuringProgress == 0)
  }

  @Test func resigningAfterMeasuringLosesToAllThreeAndATiedThirdBreaksTheStreak() {
    var resigned = PlayerProfile()
    for _ in 0..<5 { resigned.finish(win, against: resigned.nextTable) }
    var played = resigned
    let table = resigned.nextTable
    let change = resigned.resign(against: table)
    #expect(change == played.finish(loss, against: table))
    #expect(resigned.placements == played.placements)
    #expect(resigned == played)
    #expect(change.delta < 0)
    let third = Scores(blue: -11, yellow: -1, red: -11, green: -8)
    resigned.finish(third, against: resigned.nextTable)
    resigned.finish(loss, against: resigned.nextTable)
    #expect(resigned.placements.third == 1)
    #expect(resigned.consecutiveFourths == 1)
    checkTable(resigned, mode: .normal)
  }

  @Test func aFullHistoryRoundTripsAndAnotherResultCannotPartiallyMutateIt() throws {
    let count = PlayerProfile.maximumGames - 1
    let json = """
      {"rating":1000,"consecutiveFourths":\(count),
       "placements":{"first":0,"second":0,"third":0,"fourth":\(count)}}
      """
    var profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
    #expect(profile.canRecordGame)
    profile.resign(against: profile.nextTable)
    let full = try JSONDecoder().decode(PlayerProfile.self, from: JSONEncoder().encode(profile))
    #expect(profile == full)
    #expect(profile.gamesPlayed == PlayerProfile.maximumGames)
    #expect(profile.consecutiveFourths == PlayerProfile.maximumGames)
    #expect(profile.canRecordGame == false)
    #expect(profile.finish(win, against: profile.nextTable).delta == 0)
    #expect(profile.resign(against: profile.nextTable).delta == 0)
    #expect(profile == full)
  }

  @Test(arguments: [
    (1, -1, 0), (1, 2, 3), (0, 2, 1), (Int.max, 1, 0), (0, Int.max - 1, Int.max - 1),
    (PlayerProfile.maximumGames, 1, 1), (1, 1, Int.max),
  ])
  func inconsistentSavedHistoriesCannotProduceANewTable(_ counts: (Int, Int, Int)) {
    let json = """
      {
        "rating": 1000, "consecutiveFourths": \(counts.2),
        "placements": {"first": \(counts.0), "second": 0, "third": 0, "fourth": \(counts.1)}
      }
      """
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
    }
  }

  @Test(arguments: [-1e30, -10000.01, 10000.01, 1e30])
  func malformedRatingOrPreviousChangeCannotReachDisplayArithmetic(_ invalid: Double) throws {
    var profile = PlayerProfile()
    profile.resign(against: profile.nextTable)
    let data = try JSONEncoder().encode(profile)
    var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    var change = try #require(json["lastChange"] as? [String: Any])
    change["previous"] = invalid
    json["lastChange"] = change
    let badChange = try JSONSerialization.data(withJSONObject: json)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(PlayerProfile.self, from: badChange)
    }
    json["lastChange"] = nil
    json["rating"] = invalid
    let badRating = try JSONSerialization.data(withJSONObject: json)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(PlayerProfile.self, from: badRating)
    }
  }

  @Test func bothRatingBoundariesRoundTripWithASafeSignedDifference() throws {
    let json = """
      {"rating":10000,"consecutiveFourths":0,"placements":{"first":5,"second":0,"third":0,"fourth":0},
       "lastChange":{"previous":-10000,"current":10000,"placement":1}}
      """
    let profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
    let change = try #require(profile.lastChange)
    #expect(Int(change.current.rounded()) - Int(change.previous.rounded()) == 20000)
    #expect(
      try JSONDecoder().decode(PlayerProfile.self, from: JSONEncoder().encode(profile)) == profile)
  }

  @Test(arguments: [
    Scores(blue: -2, yellow: -1, red: -3, green: -4),
    Scores(blue: -3, yellow: -1, red: -2, green: -4),
  ])
  func aSecondOrThirdAfterTwoFourthsRestoresNormalTables(_ scores: Scores) {
    var profile = PlayerProfile()
    for _ in 0..<2 { profile.finish(loss, against: profile.nextTable) }
    #expect(profile.tableMode == .relief)
    profile.finish(scores, against: profile.nextTable)
    #expect(profile.consecutiveFourths == 0)
    checkTable(profile, mode: .normal)
  }

  private func checkTable(_ profile: PlayerProfile, mode: TableMode) {
    #expect(profile.tableMode == mode)
    let table = profile.nextTable
    for (actual, offset) in [
      (table.rival, mode.offsets.rival), (table.firstOther, mode.offsets.firstOther),
      (table.secondOther, mode.offsets.secondOther),
    ] {
      let target = profile.rating + Double(offset)
      let expected = Level.allCases.min {
        abs(Double($0.elo) - target) < abs(Double($1.elo) - target)
      }
      #expect(actual == expected)
    }
  }
}
