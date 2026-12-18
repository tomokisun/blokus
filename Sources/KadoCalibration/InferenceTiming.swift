import KadoAI
import Synchronization

final class InferenceTiming: PositionEvaluator {
  struct Sample {
    var positions = 0
    var calls = 0
    var milliseconds = 0.0
  }

  private let model: any PositionEvaluator
  private final class Log: Sendable {
    let sample = Mutex(Sample())
  }
  private let log: Log
  var batchSize: Int { model.batchSize }

  init(_ model: any PositionEvaluator) {
    self.model = model
    self.log = Log()
  }

  private init(_ model: any PositionEvaluator, log: Log) {
    self.model = model
    self.log = log
  }

  func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? {
    model.evaluator(for: weights).map { InferenceTiming($0, log: log) }
  }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    let start = ContinuousClock.now
    defer {
      let elapsed = start.duration(to: .now).milliseconds
      log.sample.withLock {
        $0.positions += inputs.count
        $0.calls += 1
        $0.milliseconds += elapsed
      }
    }
    return try await model.evaluate(inputs)
  }

  func take() -> Sample {
    log.sample.withLock {
      let result = $0
      $0 = Sample()
      return result
    }
  }
}
