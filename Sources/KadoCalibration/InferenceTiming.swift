import KadoAI
import Synchronization

final class InferenceTiming: PositionEvaluator {
  private let model: any PositionEvaluator
  private let durations = Mutex<[Double]>([])
  var batchSize: Int { model.batchSize }

  init(_ model: any PositionEvaluator) {
    self.model = model
  }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    let start = ContinuousClock.now
    defer {
      let elapsed = start.duration(to: .now).milliseconds
      durations.withLock { $0.append(elapsed) }
    }
    return try await model.evaluate(inputs)
  }

  var calls: [Double] {
    durations.withLock { $0 }
  }
}
