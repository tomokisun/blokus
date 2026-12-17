import KadoAI
import KadoNeural
import Synchronization

final class InferenceTiming: PositionEvaluator {
  private let model: KadoNetwork
  private let durations = Mutex<[Double]>([])
  var batchSize: Int { model.batchSize }

  init(_ model: KadoNetwork) {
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
