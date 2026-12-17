import Foundation
import KadoRules
import Testing

@testable import KadoAI
@testable import KadoMatchmaking

struct GamePerformanceTests {
  @Test func aForcedBlueEndgameRemainsExcludedAfterSavingAndResuming() async throws {
    for offset in 0..<8 {
      var position = Position()
      while let player = position.turn {
        let moves = position.legalMoves()
        let move = moves[(moves.count - 1 + offset) % moves.count]
        if player == .blue, moves.count <= 3 {
          let decision = try await MoveAnalysis.analyze(move, in: position, until: nil)
          let saved = try JSONEncoder().encode(decision)
          let resumed = try JSONDecoder().decode(MoveAnalysis.self, from: saved)
          #expect(resumed == decision)
          #expect(resumed.isForced)
          #expect(GamePerformance(analyses: [resumed]) == nil)
          return
        }
        try position.play(move)
      }
    }
    Issue.record("The endgames did not exercise a forced blue decision")
  }

  @Test func higherRankAndLowerLossNeverGiveALowerPerformance() throws {
    let values = (0...100).map(Double.init)
    let ratings = try values.indices.map { chosen in
      let analysis = try decision(0, values: values, chosen: chosen)
      return try #require(GamePerformance(analyses: [analysis])).rating
    }
    #expect(zip(ratings, ratings.dropFirst()).allSatisfy(<=))
    #expect(try #require(ratings.first) < #require(ratings.last))
    let model = PerformanceModel.calibrated
    for curve in [model.development, model.territory] {
      #expect(curve.weights.indices.allSatisfy { curve.weights[$0] >= 0 })
      for knot in curve.knots {
        #expect(abs(curve.rating(at: knot.quality) - knot.elo) < 1e-7)
      }
    }
  }

  @Test func resultsFromAnotherAnalyserNeverEnterTheCompiledScale() async throws {
    let position = Position()
    let move = try #require(position.legalMoves().first)
    let analyser = MoveAnalyser(identifier: "unfitted") { decision in
      MoveEvaluation(values: decision.legalMoves.indices.map(Double.init))
    }
    let other = try await analyser.analyze(move, in: position, until: nil)
    let matching = try decision(0)
    #expect(GamePerformance(analyses: [other]) == nil)
    #expect(GamePerformance(analyses: [matching]) != nil)
    #expect(GamePerformance(analyses: [other, matching]) == GamePerformance(analyses: [matching]))
  }

  @Test func unversionedSavedAnalysesDecodeButNeedReanalysisBeforeRating() throws {
    let json = """
      {
        "player":0,"move":{"orientation":{"piece":0,"index":0},"origin":{"row":19,"column":0}},
        "piecesPlaced":0,"legalMoveCount":58,"rankPercentile":0.0,"normalizedLoss":3.9,
        "isForced":false,"matchesReplySearch":false
      }
      """
    let saved = try JSONDecoder().decode(MoveAnalysis.self, from: Data(json.utf8))
    #expect(saved.analyserID == nil)
    #expect(Position().isLegal(saved.move))
    #expect(GamePerformance(analyses: [saved]) == nil)
    let rescored = try decision(0)
    #expect(GamePerformance(analyses: [saved, rescored])?.decisionCount == 1)
  }

  @Test func improvingTheReferenceForTheSameDevelopmentScoreCannotHurt() throws {
    let move = try #require(Position().legalMoves().first)
    let values = (0..<48).map(Double.init)
    let fixed = MoveAnalysis.Quality(values: values, chosen: 32)
    let ratings = try values.indices.map { chosen in
      let analysis = MoveAnalysis(
        player: .blue, move: move, piecesPlaced: 5, values: values, chosen: chosen,
        analyserID: GamePerformance.analyserID, development: fixed,
        forecastPercentile: Double(chosen) / Double(values.count - 1))
      return try #require(GamePerformance(analyses: [analysis])).rating
    }
    #expect(zip(ratings, ratings.dropFirst()).allSatisfy(<=))
  }

  @Test func forcedChoicesAndOtherSeatsProvideNoSkillEvidence() throws {
    let exclusions = try [
      decision(0, values: [1, 0]), decision(1, values: [1, 1, 1, 1]),
      decision(2, player: .green),
    ]
    let informative = try decision(3)
    #expect(GamePerformance(analyses: []) == nil)
    #expect(GamePerformance(analyses: exclusions) == nil)
    let single = try #require(GamePerformance(analyses: [informative]))
    #expect(GamePerformance(analyses: exclusions + [informative, informative]) == single)
  }

  @Test func fourDistinctDecisionsHalveUncertaintyEvenWhenTheyArriveOutOfOrder() throws {
    let analyses = try (0..<4).map { try decision($0) }
    let one = try #require(GamePerformance(analyses: Array(analyses.prefix(1))))
    let four = try #require(GamePerformance(analyses: analyses.reversed()))
    #expect(four.decisionCount == 4)
    #expect(four.uncertainty > 0)
    #expect(2 * four.uncertainty == one.uncertainty)
    #expect(four == GamePerformance(analyses: analyses))
  }

  @Test func matchingReplySearchMoreOftenAndImprovingEitherPhaseCannotHurt() throws {
    let move = try #require(Position().legalMoves().first)
    func rating(early: Int, late: Int, matches: Int) throws -> Double {
      let decisions = (0..<16).map { turn in
        MoveAnalysis(
          player: .blue, move: move, piecesPlaced: turn, values: [0, 1, 2, 3, 4, 5],
          chosen: turn < 8 ? early : late,
          matchesReplySearch: turn < 8 ? turn < matches : nil,
          analyserID: GamePerformance.analyserID)
      }
      return try #require(GamePerformance(analyses: decisions)).rating
    }
    let base = try rating(early: 2, late: 2, matches: 1)
    #expect(try rating(early: 4, late: 2, matches: 1) >= base)
    #expect(try rating(early: 2, late: 4, matches: 1) >= base)
    #expect(try rating(early: 2, late: 2, matches: 6) >= base)
  }

  private func decision(
    _ turn: Int, values: [Double] = [0, 1, 2, 3], chosen: Int = 0, player: Player = .blue
  ) throws -> MoveAnalysis {
    let move = try #require(Position().legalMoves().first)
    return MoveAnalysis(
      player: player, move: move, piecesPlaced: turn, values: values, chosen: chosen,
      analyserID: GamePerformance.analyserID)
  }
}
