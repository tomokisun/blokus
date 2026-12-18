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
      try await Task.sleep(for: .seconds(3))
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
