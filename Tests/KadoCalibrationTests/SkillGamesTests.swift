import KadoAI
import KadoRules
import Testing

@testable import KadoCalibration

struct SkillGamesTests {
  @Test func timingEveryDecisionKeepsTheSeededScoresEvenIfAnAnalysisExpires() async throws {
    let match = Match(
      levels: Seats(blue: .weakest, yellow: .weakest, red: .weakest, green: .weakest),
      seed: 622)
    let offline = try await match.skillGame()
    let timed = try await match.skillGame(analysis: .interactive)
    let scoresOnly = try await match.skillGame(analysis: .disabled)
    #expect(offline.scores == timed.scores)
    #expect(offline.scores == scoresOnly.scores)
    #expect(offline.analyses.count == timed.milliseconds.count)
    #expect(timed.analyses.allSatisfy(offline.analyses.contains))
    #expect(scoresOnly.analyses.isEmpty)
    #expect(scoresOnly.milliseconds.isEmpty)
  }

  @Test func aDifferentEvaluatorScoresTheSameBlueDecisionsWithoutChangingPlay() async throws {
    let match = Match(
      levels: Seats(blue: .weakest, yellow: .weakest, red: .weakest, green: .weakest),
      seed: 732)
    let scores = try await match.play()
    let game = try await match.skillGame(analyser: .territory)
    #expect(game.scores == scores)
    #expect(game.analyses.isEmpty == false)
    #expect(game.analyses.allSatisfy { $0.analyserID == MoveAnalyser.territory.identifier })
    #expect(game.analyses.allSatisfy { $0.forecastPercentile == nil })
  }

  @Test func everyRoundCoversTheEntireLadderAndRotatesEachQuartetThroughBlue() {
    let games = SkillGames.schedule(rounds: 1, seed: 7)
    #expect(Set(games.map(\.levels.blue)) == Set(Level.allCases))
    #expect(games.count.isMultiple(of: 4))
    for start in stride(from: 0, to: games.count, by: 4) {
      let quartet = games[start..<(start + 4)]
      for player in Player.allCases {
        #expect(quartet.map { $0.levels[player] }.sorted() == quartet.map(\.levels.blue).sorted())
      }
    }
    let repeated = SkillGames.schedule(rounds: 1, seed: 7)
    #expect(games.map(\.seed) == repeated.map(\.seed))
    #expect(games.map(\.levels) == repeated.map(\.levels))
  }
}
