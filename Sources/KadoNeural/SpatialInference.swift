import KadoAI

actor SpatialInference: SpatialEvaluator {
  nonisolated let batchCounts: [Int]
  private var available: [any SpatialEvaluator]
  private var waiting = [CheckedContinuation<any SpatialEvaluator, Never>]()

  init(_ models: [any SpatialEvaluator]) {
    precondition(!models.isEmpty)
    batchCounts = models[0].batchCounts
    available = models
  }

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    try Task.checkCancellation()
    let model: any SpatialEvaluator
    if let ready = available.popLast() {
      model = ready
    } else {
      model = await withCheckedContinuation { waiting.append($0) }
    }
    defer {
      if waiting.isEmpty {
        available.append(model)
      } else {
        waiting.removeFirst().resume(returning: model)
      }
    }
    try Task.checkCancellation()
    return try await model.predict(inputs)
  }
}
