import KadoAI
import KadoRules
import Testing

@testable import KadoMatchmaking

struct DecisionHistoryTests {
  private func decisions(_ count: Int) throws -> DecisionHistory {
    var position = Position()
    var history = DecisionHistory()
    while history.pending.count < count {
      let move = try #require(position.legalMoves().first)
      if position.turn == .blue { history.remember(move, before: position) }
      try position.play(move)
    }
    return history
  }

  @Test func onlyTimeoutsAreRetriedAndKeepTheirOriginalPosition() async throws {
    var history = try decisions(4)
    let pending = history.pending
    let accepted = try await pending[0].evaluate(using: .reference, until: .now + .seconds(3))
    let failed = MoveAnalyser(identifier: GamePerformance.analyserID) { _ in
      throw MoveAnalysis.AnalysisError.invalidEvaluation
    }
    history.resolve(0, result: accepted)
    history.resolve(1, result: try await pending[1].evaluate(using: .reference, until: .now))
    history.resolve(2, result: try await pending[2].evaluate(using: failed))
    history.resolve(3, result: accepted)
    #expect(history.failures == [1: .timeout, 2: .analysisError, 3: .verificationMismatch])
    let expected = pending[1].before
    let retry = MoveAnalyser(identifier: GamePerformance.analyserID) { item in
      #expect(item.position == expected)
      let deadline = try #require(item.deadline)
      #expect(deadline - .now > .milliseconds(250))
      return MoveEvaluation(values: item.legalMoves.indices.map(Double.init))
    }
    let settled = try await history.settling(using: retry)
    #expect(settled.completed.map(\.piecesPlaced) == [0, 1])
    #expect(settled.recoveredTimeouts == [1])
    #expect(settled.failures == [2: .analysisError, 3: .verificationMismatch])
    #expect(settled.hasTimeouts == false)
    #expect(history.completed.count == 1)
  }

  @Test func allRetriesShareOneDeadlineAndCompletedRecordsSurviveTheCap() async throws {
    var history = try decisions(4)
    let accepted = try await history.pending[0].evaluate(
      using: .reference, until: .now + .seconds(3))
    history.resolve(0, result: accepted)
    for index in 1..<4 { history.resolve(index, result: .failure(.timeout)) }
    let slow = MoveAnalyser(identifier: GamePerformance.analyserID) { item in
      #expect(item.piecesPlaced == 1)
      try await Task.sleep(for: .seconds(4))
      return MoveEvaluation(values: item.legalMoves.indices.map(Double.init))
    }
    let start = ContinuousClock.now
    let result = try await history.settling(using: slow, budget: .milliseconds(40))
    #expect(ContinuousClock.now - start < .seconds(1))
    #expect(result.completed == history.completed)
    #expect(result.failures == history.failures)
  }

  @Test func cancellingTheFinalAnalysisLeavesTheHistoryAvailableForResume() async throws {
    var history = try decisions(1)
    history.resolve(0, result: .failure(.timeout))
    let original = history
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await original.settling(using: .reference)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(history.hasTimeouts)
    #expect(history.pending.isEmpty)
  }
}
