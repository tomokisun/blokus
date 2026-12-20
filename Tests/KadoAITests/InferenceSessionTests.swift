import Dispatch
import KadoRules
import Testing

@testable import KadoAI

private actor DelayedNetwork: PositionEvaluator {
  let batchSize = 4
  private var calls = 0
  private(set) var firstPending = false

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    calls += 1
    let id = calls
    if id == 1 {
      firstPending = true
      defer { firstPending = false }
      try await Task { try await Task.sleep(for: .milliseconds(900)) }.value
    }
    let result = PositionEstimate(
      components: Array(repeating: Float(id), count: PositionEstimate.width))!
    return Array(repeating: result, count: inputs.count)
  }
}

private actor RequestPriority: PositionEvaluator {
  let batchSize = 1
  private(set) var observed: TaskPriority?

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    observed = Task.currentPriority
    return []
  }
}

struct InferenceSessionTests {
  @Test func interactiveInferenceRunsAtUserPriorityEvenWhenLaunchedFromUtilityWork() async throws {
    let network = RequestPriority()
    let work = Task(priority: .utility) {
      try await InferenceSession.withSession(
        using: network, parallelism: 1, priority: .userInitiated
      ) { service in
        _ = try await service.evaluate([])
      }
    }
    try await work.value
    let observed = try #require(await network.observed)
    #expect(observed >= .userInitiated)
  }

  @Test func aLateNativeResultDoesNotHoldTheTurnOrLeakIntoTheNextRequest() async throws {
    let executor = DispatchQueue(label: "KadoAITests.InferenceSessionTests", qos: .userInitiated)
    try await withTaskExecutorPreference(executor) {
      let network = DelayedNetwork()
      let opening = Position()
      _ = opening.legalMoves()
      try await InferenceSession.withSession(using: network, parallelism: 2) { service in
        let agent = NeuralOpponent(level: .defend, evaluator: service)
        let move = try await agent.chooseMove(
          in: opening, seed: 331, limit: SearchLimit(deadline: .now + .milliseconds(450)))
        #expect(opening.isLegal(try #require(move)))
        try #require(await network.firstPending)
        let input = PositionFeatures(opening, perspective: BoardPerspective(.blue))
        let next = try await service.evaluate([input])
        #expect(next.first?.components.first == 2)
      }
      #expect(await network.firstPending == false)
    }
  }
}

private actor SlowSpatialNetwork: PositionEvaluator, SpatialEvaluator {
  let batchSize = 4
  nonisolated var spatialEvaluator: (any SpatialEvaluator)? { self }
  private(set) var cancelled = false
  private(set) var waiting = false
  private var calls = 0

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] { [] }

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    calls += 1
    let id = calls
    if id == 1 {
      waiting = true
      defer { waiting = false }
      do {
        try await Task.sleep(for: .seconds(3))
      } catch {
        cancelled = Task.isCancelled
        throw error
      }
    }
    return Array(repeating: [Float(id)], count: inputs.count)
  }
}

extension InferenceSessionTests {
  @Test func cancellingTheOnlyRunningSpatialBatchFreesThatLaneForTheNextGame() async throws {
    let network = SlowSpatialNetwork()
    let input = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    try await InferenceSession.withSession(using: network, parallelism: 1) { session in
      let spatial = try #require(session.splitSpatialEvaluator)
      let abandoned = Task { try await spatial.predict([input], before: .now + .seconds(5)) }
      let limit = ContinuousClock.now + .seconds(1)
      while await !network.waiting && .now < limit { try await Task.sleep(for: .milliseconds(1)) }
      try #require(await network.waiting)
      abandoned.cancel()
      await #expect(throws: CancellationError.self) { try await abandoned.value }
      let result = try await spatial.predict([input], before: .now + .seconds(1))
      #expect(result == [[2]])
      #expect(await network.cancelled)
    }
  }

  @Test func aTimedOutSpatialBatchCancelsCooperativeWork() async throws {
    let network = SlowSpatialNetwork()
    let input = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    try await InferenceSession.withSession(using: network, parallelism: 2) { session in
      let spatial = try #require(session.spatialEvaluator)
      await #expect(throws: SearchLimit.Expired.self) {
        try await spatial.predict([input], before: .now + .milliseconds(200))
      }
      let result = try await spatial.predict([input], before: .now + .seconds(1))
      #expect(result == [[2]])
    }
    #expect(await network.waiting == false)
    #expect(await network.cancelled)
  }
}
