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

  @Test(arguments: Player.allCases)
  func aLiveProxyAnalysesOnlyTheSeatItWasDealt(_ player: Player) async throws {
    let match = Match(
      levels: Seats(blue: .weakest, yellow: .weakest, red: .weakest, green: .weakest), seed: 872)
    let game = try await match.skillGame(seat: player, analysis: .live)
    let decisions = game.analyses
    let reports = try #require(game.report)
    #expect(decisions.count + reports.timeouts - reports.recovered == reports.decisions)
    #expect(decisions.allSatisfy { $0.player == player })
    let performance = try #require(GamePerformance(analyses: decisions, for: player))
    #expect(performance.decisionCount >= 8)
    #expect(GamePerformance(analyses: decisions, for: player.next) == nil)
    #expect(decisions.first { $0.piecesPlaced == 0 }?.move.cells.contains(player.start) == true)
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

  @Test func trainingUsesEverySeatInTheSameGameWithoutMixingPlayers() async throws {
    let match = Match(
      levels: Seats(blue: .weakest, yellow: .weakest, red: .weakest, green: .weakest), seed: 672)
    let game = try await match.skillGame(analysis: .training)
    for player in Player.allCases {
      let sample = try await match.skillGame(seat: player)
      #expect(sample.scores == game.scores)
      #expect(sample.analyses == game.analyses.filter { $0.player == player })
      #expect(
        GamePerformance(analyses: game.analyses, for: player)
          == GamePerformance(analyses: sample.analyses, for: player))
    }
  }

  @Test func timingFourRoundsSamplesEveryLevelAtEverySeat() {
    let games = SkillGames.schedule(rounds: 4, seed: 19)
    let width = games.count / 4
    for seat in Player.allCases {
      let measured = games.enumerated().compactMap { index, game in
        SkillGames.sampledSeat(at: index, gamesPerRound: width) == seat ? game.levels[seat] : nil
      }
      #expect(Set(measured) == Set(Level.allCases))
    }
  }

  @Test func nearbyOpponentsNeverWrapFromTheChampionToTheLowestLevel() {
    let games = SkillGames.schedule(rounds: 18, seed: 20_261_228)
    var mixed = false
    let size = Player.allCases.count
    let width = games.count / 18
    var widest = 0
    for (index, game) in games.enumerated() {
      let levels = Player.allCases.map { game.levels[$0].rawValue }
      let span = levels.max()! - levels.min()!
      if (index / width).isMultiple(of: 3) {
        mixed = mixed || span >= size * 2
      } else {
        widest = max(widest, span)
      }
    }
    #expect(mixed)
    #expect(widest >= size)
    #expect(widest < size * 2)
  }

  @Test(arguments: [UInt64(0), 73, 12_361])
  func extraLevelsForAnIncompleteQuartetStayInTheirOwnBand(seed: UInt64) {
    let games = SkillGames.schedule(rounds: 3, seed: seed)
    let width = games.count / 3
    let seats = Player.allCases
    for round in 1...2 {
      let nearby = games[(round * width)..<((round + 1) * width)]
      #expect(Set(nearby.map(\.levels.blue)) == Set(Level.allCases))
      for game in nearby {
        let levels = seats.map { game.levels[$0].rawValue }
        #expect(levels.max()! - levels.min()! < 2 * seats.count)
      }
    }
  }

  @Test func everyRoundCoversTheEntireLadderAndRotatesEachQuartetThroughEverySeat() {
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
