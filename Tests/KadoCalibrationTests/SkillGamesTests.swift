import KadoAI
import KadoMatchmaking
import KadoRules
import Synchronization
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

  @Test func aLiveGameReportsTimeoutRecoverySeparatelyFromAnalysisFailures() async throws {
    let calls = Mutex([Int: Int]())
    let analyser = MoveAnalyser(identifier: GamePerformance.analyserID) { decision in
      let index = decision.piecesPlaced
      let count = calls.withLock { values in
        values[index, default: 0] += 1
        return values[index]
      }
      #expect(decision.deadline != nil)
      if index == 0 && count == 1 { throw MoveAnalysis.AnalysisError.deadlineExceeded }
      if index == 1 { throw MoveAnalysis.AnalysisError.invalidEvaluation }
      return MoveEvaluation(values: decision.legalMoves.indices.map(Double.init))
    }
    let match = Match(
      levels: Seats(blue: .weakest, yellow: .weakest, red: .weakest, green: .weakest),
      seed: 622)
    let game = try await match.skillGame(analysis: .live, analyser: analyser)
    let report = try #require(game.report)
    #expect(report.timeouts == 1)
    #expect(report.recovered == 1)
    #expect(report.errors == 1)
    #expect(report.mismatches == 0)
    #expect(report.decisions == game.analyses.count + 1)
    #expect(calls.withLock { $0[0] } == 2)
    #expect(calls.withLock { $0[1] } == 1)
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
