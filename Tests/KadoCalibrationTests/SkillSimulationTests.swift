import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import KadoCalibration

struct SkillSimulationTests {
  @Test(arguments: ["fit-skill", "validate-skill", "validate-measuring", "benchmark-skill"])
  func skillCommandsAcceptExplicitSampleCountsAndSeeds(_ name: String) throws {
    let options = try RunOptions([name, "16", "20261219"])
    #expect(options.action.rawValue == name)
    #expect(options.count == 16)
    #expect(options.seed == 20_261_219)
    #expect(RunOptions.usage.contains(name))
    #expect(options.analyser.identifier == MoveAnalyser.reference.identifier)
    let other = try RunOptions([name, "16", "20261219", MoveAnalyser.territory.identifier])
    #expect(other.analyser.identifier == MoveAnalyser.territory.identifier)
    #expect(throws: CalibrationError.invalidArguments) {
      try RunOptions([name, "16", "20261219", "missing"])
    }
  }

  @Test(arguments: ["validate-live", "measure-live"])
  func timedValidationCommandsTakeTheSameSampleCountAndSeed(_ name: String) throws {
    let options = try RunOptions([name, "10", "60148623"])
    #expect(options.action.rawValue == name)
    #expect(options.count == 10)
    #expect(options.seed == 60_148_623)
    #expect(RunOptions.usage.contains(name))
  }

  @Test func aMismatchedValidationRunStopsBeforePlayingAnyGames() async {
    let analyser = MoveAnalyser(identifier: "unknown") { _ in
      Issue.record("An uncalibrated evaluator ran")
      return MoveEvaluation(values: [])
    }
    await #expect(throws: CalibrationError.unfittedAnalyser) {
      try await SkillSimulation.validate(repetitions: 1, seed: 514, analyser: analyser)
    }
  }

  @Test func theIndependentProxyFitRecoversTenToOneOddsAgainstAFixedLadder() throws {
    let level = PlayerProfile.startingLevel
    let levels = Seats(blue: level, yellow: level, red: level, green: level)
    let won = Scores(blue: -10, yellow: -9, red: 15, green: -8)
    let lost = Scores(blue: -10, yellow: -9, red: -20, green: -8)
    let results = (0...10).map {
      ProxyRating.Result(levels: levels, scores: $0 == 0 ? lost : won, seat: .red)
    }
    let fit = try ProxyRating.fit(style: .largePieces, results: results)
    #expect(abs(fit.elo - Double(level.elo) - 400) < 1e-6)
    #expect(fit.standardError > 0)
    #expect(throws: CalibrationError.insufficientResults) {
      try ProxyRating.fit(style: .largePieces, results: Array(results.dropFirst()))
    }
  }

  @Test func medianPercentileAndInclusiveSuccessUseAbsoluteErrors() {
    let summary = ErrorSummary([-200, -75, 10, 0, 12, 15, 15, 32, 60, 81])
    #expect(summary.median == 23.5)
    #expect(summary.p80 == 75)
    #expect(summary.within75 == 0.8)
  }

  @Test func smallChangesAcrossTheTruthAreNotWideOscillations() {
    #expect(SkillReport.reversals([100, 42, -50, 25, -10, 95, 12]) == 0)
    #expect(SkillReport.reversals([100, 0, -76, 0, 90]) == 2)
  }

  @Test func stoppingAfterMeasuringPreservesBothProfilesAndTheirRivals() async throws {
    let level = Level.weakest
    let proxy = ProxyRating(level: level, style: .ladder, elo: Double(level.elo), standardError: 0)
    let simulation = SkillSimulation(proxy: proxy, seed: 722)
    let short = try await simulation.play(games: PlayerProfile.measuringGames)
    let longer = try await simulation.play(games: PlayerProfile.measuringGames + 1)
    #expect(short.steps.count == PlayerProfile.measuringGames)
    #expect(short.steps.first?.seating.human == .blue)
    #expect(Set(short.steps.dropFirst().map { $0.seating.human }) == Set(Player.allCases))
    #expect(short.steps.allSatisfy { $0.performanceError != nil })
    #expect(short.steps.allSatisfy { $0.normalScores == nil && $0.baselineNormalScores == nil })
    for (early, extended) in zip(short.steps, longer.steps) {
      #expect(early.seating == extended.seating)
      #expect(early.error == extended.error)
      #expect(early.baselineError == extended.baselineError)
      #expect(early.rivalDifference == extended.rivalDifference)
    }
  }

  @Test func theFirstGameSharesTheWelcomeTableAndTheBaselineReceivesNoAnalyses() async throws {
    let level = PlayerProfile.startingLevel
    let proxy = ProxyRating(level: level, style: .ladder, elo: Double(level.elo), standardError: 0)
    let analyser = try #require(
      RunOptions.analysers.first { $0.identifier == GamePerformance.analyserID })
    let simulation = SkillSimulation(proxy: proxy, seed: 919, analyser: analyser)
    let run = try await simulation.play(games: 1)
    let step = try #require(run.steps.first)
    var random = RandomStream(seed: simulation.seed)
    var baseline = PlayerProfile()
    let table = baseline.nextTable.assigning(step.seating)
    let match = Match(levels: Fixture(proxy: level, table: table).levels, seed: random.next())
    let scores = try await match.play()
    baseline.finish(scores, against: table)
    #expect(step.baselineError == baseline.rating - proxy.elo)
    #expect(step.normalScores == nil)
    #expect(step.baselineNormalScores == nil)
    #expect(step.performanceError != nil)
  }
}
