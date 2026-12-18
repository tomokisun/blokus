import KadoAI
import KadoRules
import Testing

@testable import KadoCalibration

struct ChallengeTests {
  @Test func aChallengeCountsTheThreeRivalsSeparatelyAndSplitsTies() throws {
    let anchor = try #require(Level(rawValue: 20))
    let levels = Seats(blue: Level.strongest, yellow: anchor, red: anchor, green: anchor)
    let match = Match(levels: levels, seed: 91)
    let final = Scores(blue: -3, yellow: -4, red: -3, green: -1)
    let record = Matchup(.strongest, against: anchor, matches: [match], scores: [final])
    #expect(record.wins == 1)
    #expect(record.losses == 1)
    #expect(record.draws == 1)
    #expect(record.meanMargin == -1.0 / 3)
    #expect(record.rate == 0.5)
  }

  #if !DEBUG
    @Test func theTopSearchLevelWinsMostComparisonsAtRotatedLevelTwentyTables() async throws {
      let matches = SelfPlay.challenge(
        rounds: 6, seed: 2718, champion: .strongestSearch, anchor: try #require(Level(rawValue: 20))
      )
      let scores = try await SelfPlay.play(matches, workers: 4)
      var points = 0.0
      var winningTables = 0
      for (match, final) in zip(matches, scores) {
        let seat = try #require(Player.allCases.first { match.levels[$0] == .strongestSearch })
        var tablePoints = 0.0
        for opponent in Player.allCases where opponent != seat {
          tablePoints += final.pairwisePoints(for: seat, against: opponent)
        }
        if tablePoints > 1.5 { winningTables += 1 }
        points += tablePoints
      }
      #expect(points >= 0.70 * Double(3 * matches.count))
      #expect(winningTables >= 17)
    }
  #endif
}
