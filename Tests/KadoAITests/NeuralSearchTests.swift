import Dispatch
import KadoRules
import Testing

@testable import KadoAI

private actor ScoringProbe: PositionEvaluator {
  let batchSize = 8
  let preferredPiece: Piece?
  let preferredLeaf: Int?
  let expiresOnCall: Int?
  var calls: [Int] = []

  init(piece: Piece? = nil, leaf: Int? = nil, expiresOnCall: Int? = nil) {
    preferredPiece = piece
    preferredLeaf = leaf
    self.expiresOnCall = expiresOnCall
  }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    calls.append(inputs.count)
    if calls.count == expiresOnCall { throw SearchLimit.Expired() }
    return inputs.indices.map { index in
      var output = Array(repeating: Float.zero, count: PositionEstimate.width)
      if let preferredPiece {
        output[PolicyEncoding.pieceOffset + Int(preferredPiece.rawValue)] = 1_000
      }
      if inputs.count > 1 && preferredLeaf == index {
        output[PolicyEncoding.size + 3] = 20
      }
      return PositionEstimate(components: output)!
    }
  }
}

private actor SuspendedEvaluator: PositionEvaluator {
  let batchSize = 4
  private(set) var cancelled = false

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    do {
      try await Task.sleep(for: .seconds(2))
    } catch {
      cancelled = true
      throw error
    }
    return []
  }
}

struct NeuralSearchTests {
  @Test func aStalledEvaluatorIsCancelledAndTheOpponentKeepsALegalMove() async throws {
    let executor = DispatchQueue(label: "KadoAITests.NeuralSearchTests", qos: .userInitiated)
    try await withTaskExecutorPreference(executor) {
      let evaluator = SuspendedEvaluator()
      let opponent = NeuralOpponent(level: .defend, evaluator: evaluator)
      let position = Position()
      _ = position.legalMoves()
      let move = try await opponent.chooseMove(
        in: position, seed: 92, limit: SearchLimit(deadline: .now + .milliseconds(450)))
      #expect(position.isLegal(try #require(move)))
      #expect(await evaluator.cancelled)
    }
  }

  @Test func theNetworkCanReorderLegalOpeningMoves() async throws {
    let position = Position()
    let candidates = PolicyCandidate.ranked(in: position, for: .blue)
    let alternative = try #require(
      candidates.prefix(32).first {
        $0.placement.orientation.piece != candidates[0].placement.orientation.piece
      })
    let piece = alternative.placement.orientation.piece
    let probe = ScoringProbe(piece: piece)
    let opponent = NeuralOpponent(level: .immediate8, evaluator: probe)
    let selected = try await opponent.chooseMove(
      in: position, seed: 33, limit: SearchLimit(deadline: nil))
    #expect(selected?.piece == piece)
    #expect(await probe.calls == [1])
  }

  @Test func changingOnlyTheBatchedLeafValuesChangesTheDecision() async throws {
    var position = Position()
    for _ in 0..<8 {
      let legal = position.legalMoves()
      try position.play(try #require(legal.last))
    }
    try #require(position.legalMoves().count >= 8)
    var selected = [Move]()
    for leaf in [0, 7] {
      let probe = ScoringProbe(leaf: leaf)
      let opponent = NeuralOpponent(level: .immediate8, evaluator: probe)
      let move = try await opponent.chooseMove(
        in: position, seed: 44, limit: SearchLimit(deadline: nil))
      selected.append(try #require(move))
      #expect(await probe.calls == [1, 8])
    }
    #expect(selected[0] != selected[1])
  }

  @Test func expiringOnTheSecondBatchRetainsTheFirstBatchWinner() async throws {
    var position = Position()
    for _ in 0..<8 {
      try position.play(try #require(position.legalMoves().last))
    }
    try #require((16...640).contains(position.legalMoves().count))
    let budget = SearchLimit(deadline: nil)
    let completed = NeuralOpponent(level: .immediate8, evaluator: ScoringProbe(leaf: 7))
    let expected = try await completed.chooseMove(in: position, seed: 44, limit: budget)
    let probe = ScoringProbe(leaf: 7, expiresOnCall: 3)
    let interrupted = NeuralOpponent(level: .immediate16, evaluator: probe)
    let actual = try await interrupted.chooseMove(in: position, seed: 44, limit: budget)
    #expect(await probe.calls == [1, 8, 8])
    #expect(expected == actual)
  }

  @Test func skillCalibrationRejectsAnIncompleteBatchInsteadOfLabellingAPartialSearch() async throws
  {
    var position = Position()
    for _ in 0..<8 {
      try position.play(try #require(position.legalMoves().last))
    }
    let probe = ScoringProbe(leaf: 7, expiresOnCall: 3)
    let agent = NeuralOpponent(level: .immediate16, evaluator: probe)
    await Opponent.$offlineSkillCalibration.withValue(true) {
      await #expect(throws: SearchLimit.Expired.self) {
        try await agent.chooseMove(in: position, seed: 44, limit: SearchLimit(deadline: nil))
      }
    }
    #expect(await probe.calls == [1, 8, 8])
  }

  @Test(arguments: [0, 35])
  func aShortDeadlineKeepsALegalFallbackWithoutStartingInference(_ milliseconds: Int) async throws {
    let probe = ScoringProbe()
    let opponent = NeuralOpponent(level: .reply16, evaluator: probe)
    let position = Position()
    let move = try await opponent.chooseMove(
      in: position, seed: 23, limit: SearchLimit(deadline: .now + .milliseconds(milliseconds)))
    #expect(position.isLegal(try #require(move)))
    #expect(await probe.calls.isEmpty)
  }

  @Test func aCancelledRequestNeverCallsTheModel() async {
    let probe = ScoringProbe()
    let opponent = NeuralOpponent(level: .forecast, evaluator: probe)
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await opponent.chooseMove(in: Position(), seed: 1)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await probe.calls.isEmpty)
  }
}
