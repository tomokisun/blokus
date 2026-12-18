import KadoRules
import Testing

@testable import KadoAI

private struct Prediction: PositionEvaluator {
  let batchSize = 4
  let value: Float

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    let output = PositionEstimate(
      components: .init(repeating: value, count: PositionEstimate.width))!
    return Array(repeating: output, count: inputs.count)
  }
}

private struct Models: PositionEvaluator {
  let batchSize = 4
  let original = Prediction(value: 1)
  let refined = Prediction(value: 2)

  func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? {
    weights == .original ? original : refined
  }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try await original.evaluate(inputs)
  }
}

struct CheckpointTests {
  @Test func selectingAnotherCheckpointKeepsTheSameBoundedSessionAndOriginalPrediction()
    async throws
  {
    let input = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    let expired = try await InferenceSession.withSession(using: Models(), parallelism: 1) {
      session in
      let selected = try #require(session.evaluator(for: .refined))
      let prior = try await session.evaluate([input])
      let result = try await selected.evaluate([input])
      let after = try await session.evaluate([input])
      #expect(prior[0].components[0] == 1)
      #expect(result[0].components[0] == 2)
      #expect(after[0].components == prior[0].components)
      return selected
    }
    await #expect(throws: SearchLimit.Expired.self) {
      try await expired.evaluate([input])
    }
  }

  @Test func aMissingCheckpointCannotUseTheOriginalWeightsSilently() async throws {
    let network = Prediction(value: 1)
    let opponent = NeuralOpponent(level: .tree(.tree, weights: .refined), evaluator: network)
    await #expect(throws: Opponent.ModelUnavailable.self) {
      try await opponent.chooseMove(in: Position(), seed: 17)
    }
  }
}
