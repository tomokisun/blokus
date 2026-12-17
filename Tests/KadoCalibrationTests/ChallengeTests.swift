import KadoAI
import KadoRules
import Testing

@testable import KadoCalibration

#if !DEBUG
  struct ChallengeTests {
    @Test func theTopLevelWinsMostComparisonsAtRotatedLevelTwentyTables() async throws {
      let matches = SelfPlay.challenge(rounds: 6, seed: 2718)
      let scores = try await SelfPlay.play(matches, workers: 4)
      var points = 0.0
      var winningTables = 0
      for (match, final) in zip(matches, scores) {
        let seat = try #require(Player.allCases.first { match.levels[$0] == .strongest })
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
  }
#endif
