import KadoRules
import Testing

@testable import KadoAI

struct MoveAnalysisTests {
  @Test func theBestOpeningBeatsSpendingTheSingleSquare() async throws {
    let position = Position()
    let moves = position.placements()
    let evaluation = Territory(position, for: .blue)
    let best = try #require(
      moves.max { evaluation.value(of: $0) < evaluation.value(of: $1) })
    let weak = Move(orientation: Piece.monomino.initialOrientation, origin: Player.blue.start)
    let good = try await MoveAnalysis.analyze(best.move, in: position, until: nil)
    let bad = try await MoveAnalysis.analyze(weak, in: position)
    #expect(good.legalMoveCount == position.legalMoves().count)
    #expect(good.isForced == false)
    #expect(good.phase == .opening)
    #expect(good.rankPercentile == 1)
    #expect(good.normalizedLoss == 0)
    #expect(good.forecastPercentile == 1)
    #expect(good.analyserID == MoveAnalyser.reference.identifier)
    #expect(bad.rankPercentile < good.rankPercentile)
    #expect(bad.normalizedLoss > good.normalizedLoss)
    #expect(bad.matchesReplySearch == false)
    #expect(try await MoveAnalysis.analyze(weak, in: position) == bad)
  }

  @Test func anInjectedEvaluatorControlsRankLossAndTheForecastOrder() async throws {
    let position = Position()
    let moves = position.legalMoves()
    let selected = try #require(moves.first)
    let analyser = MoveAnalyser(identifier: "test") { decision in
      try decision.checkCancellation()
      #expect(decision.player == .blue)
      #expect(decision.legalMoves == moves)
      #expect(decision.chosenIndex == 0)
      return MoveEvaluation(values: moves.indices.map(Double.init), forecastOrder: [2, 0])
    }
    let result = try await analyser.analyze(selected, in: position, until: nil)
    #expect(result.analyserID == "test")
    #expect(result.rankPercentile == 0)
    #expect(result.valueLoss == Double(moves.count - 1))
    #expect(result.forecastPercentile == 0.5)
  }

  @Test func malformedEvaluatorResultsAreRejectedBeforeTheyReachTheProfile() async throws {
    let position = Position()
    let moves = position.legalMoves()
    let move = try #require(moves.first)
    let values = moves.indices.map(Double.init)
    for invalid in [
      MoveEvaluation(values: []),
      MoveEvaluation(values: Array(repeating: Double.nan, count: moves.count)),
      MoveEvaluation(values: values, forecastOrder: [0, 0]),
      MoveEvaluation(values: values, forecastOrder: [moves.count]),
    ] {
      let analyser = MoveAnalyser(identifier: "test") { _ in invalid }
      await #expect(throws: MoveAnalysis.AnalysisError.invalidEvaluation) {
        try await analyser.analyze(move, in: position, until: nil)
      }
    }
  }

  @Test func theReferenceSearchUsesFullStrengthWithoutRandomTieBreaking() async throws {
    try await verifyReference(in: Position())
  }

  @Test func theReferenceRecognizesTheBestDeterministicFinalScoreForecast() async throws {
    var position = Position()
    for ply in 0..<48 {
      let moves = position.legalMoves()
      try #require(moves.isEmpty == false)
      try position.play(moves[(ply * 71 + 5) % moves.count])
    }
    let player = try #require(position.turn)
    let plan = SearchPlan(
      level: Level.strongestSearch.rawValue, pieces: position[player].inventory.piecesLeft)
    let territory = Territory(position, for: player)
    let moves = position.placements()
    try #require(moves.count > 3)
    let candidates = moves.sorted { territory.value(of: $0) > territory.value(of: $1) }
      .prefix(plan.candidates(for: moves.count))
    try #require(candidates.count > 1)
    var playout = Playout(player: player, limit: SearchLimit(deadline: nil))
    let scores = try candidates.map { placement in
      let result = try playout.value(after: placement, in: position, seed: 17, principal: true)
      #expect(try playout.principalValue(after: placement, in: position) == result)
      return result + plan.prior * territory.value(of: placement)
    }
    let best = try #require(scores.indices.max { scores[$0] < scores[$1] })
    let move = candidates[best].move
    let first = try await MoveAnalysis.analyze(move, in: position, until: nil)
    let repeated = try await MoveAnalyser.reference.analyze(move, in: position, until: nil)
    #expect(first.forecastPercentile == 1)
    #expect(first == repeated)
    let staticOnly = try await MoveAnalyser.territory.analyze(move, in: position, until: nil)
    #expect(staticOnly.forecastPercentile == nil)
    #expect(staticOnly.rankPercentile == first.rankPercentile)
    #expect(staticOnly.normalizedLoss == first.normalizedLoss)
  }

  @Test func aWideBoardStillRecognizesAReplyWinnerBeyondTheFirstFourCandidates() async throws {
    var position = Position()
    for _ in 0..<12 {
      let player = try #require(position.turn)
      let move = try Choice.reply(in: position, for: player)
      position.playGenerated(move.placement)
    }
    try #require(position.turn == .blue)
    try #require(position.legalMoves().count > 256)
    try await verifyReference(in: position, skipping: 4)
  }

  private func verifyReference(in position: Position, skipping: Int = 0) async throws {
    let field = Evaluation(position, for: .blue)
    let choices = position.placements().map {
      Choice(placement: $0, priority: field.value(of: $0, skill: 1))
    }.sorted { $0.priority > $1.priority }
    let search = ReplySearch(position: position, player: .blue, forecast: nil)
    let winner = try #require(try await search.select(from: Array(choices.prefix(16))))
    #expect(choices.prefix(skipping).allSatisfy { $0.placement.move != winner.move })
    let analysis = try await MoveAnalysis.analyze(winner.move, in: position, until: nil)
    #expect(analysis.matchesReplySearch == true)
  }

  @Test func expiredAnalysisNeverReturnsStaleEvidence() async throws {
    let move = try #require(Position().legalMoves().first)
    await #expect(throws: MoveAnalysis.AnalysisError.deadlineExceeded) {
      try await MoveAnalysis.analyze(move, in: Position(), until: .now)
    }
  }

  @Test(arguments: [[0.0], [0, 1], [0, 1, 2], [1, 1, 1, 1], [1, 1, 1.01, 1.02]])
  func fewOrIndistinguishableChoicesAreForced(_ values: [Double]) throws {
    let move = try #require(Position().legalMoves().first)
    let analysis = MoveAnalysis(
      player: .blue, move: move, piecesPlaced: 17, values: values, chosen: 0)
    #expect(analysis.isForced)
    #expect(analysis.normalizedLoss.isFinite)
    #expect(analysis.rankPercentile.isFinite)
    #expect(analysis.phase == .endgame)
  }

  @Test func equallyGoodPlacementsShareTheBestRank() throws {
    let move = try #require(Position().legalMoves().first)
    let analysis = MoveAnalysis(
      player: .blue, move: move, piecesPlaced: 5, values: [4, 2, 4, 0], chosen: 2)
    #expect(analysis.rankPercentile == 1)
    #expect(analysis.isForced == false)
    #expect(analysis.phase == .middle)
  }

  @Test func anIllegalChoiceCannotBeAnalyzed() async {
    let move = Move(orientation: Piece.monomino.initialOrientation, origin: Player.red.start)
    await #expect(throws: RuleViolation.mustCoverStart) {
      try await MoveAnalysis.analyze(move, in: Position())
    }
  }

  @Test func aCancelledAnalysisDoesNotReturnPartialResults() async throws {
    let move = try #require(Position().legalMoves().first)
    let request = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await MoveAnalysis.analyze(move, in: Position())
    }
    await #expect(throws: CancellationError.self) { try await request.value }
  }
}
