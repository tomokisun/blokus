import KadoAI
import Synchronization

final class InferenceTiming: PositionEvaluator {
  struct Sample {
    var positions = 0
    var calls = 0
    var milliseconds = 0.0
  }

  private let model: any PositionEvaluator
  private let sample = Mutex(Sample())
  var batchSize: Int { model.batchSize }

  init(_ model: any PositionEvaluator) {
    self.model = model
  }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    let start = ContinuousClock.now
    defer {
      let elapsed = start.duration(to: .now).milliseconds
      sample.withLock {
        $0.positions += inputs.count
        $0.calls += 1
        $0.milliseconds += elapsed
      }
    }
    return try await model.evaluate(inputs)
  }

  func take() -> Sample {
    sample.withLock {
      let result = $0
      $0 = Sample()
      return result
    }
  }
}
