import Synchronization

private final class InferenceRequest: Sendable {
  let inputs: [PositionFeatures]
  let model: any PositionEvaluator
  let reply: AsyncThrowingStream<[PositionEstimate], any Error>.Continuation
  private let abandoned = Mutex(false)

  init(
    _ inputs: [PositionFeatures], model: any PositionEvaluator,
    reply: AsyncThrowingStream<[PositionEstimate], any Error>.Continuation
  ) {
    self.inputs = inputs
    self.model = model
    self.reply = reply
  }

  func abandon() {
    abandoned.withLock { $0 = true }
    reply.finish(throwing: CancellationError())
  }

  func run() async {
    guard !abandoned.withLock({ $0 }) else { return }
    do {
      try Task.checkCancellation()
      let estimates = try await model.evaluate(inputs)
      reply.yield(estimates)
      reply.finish()
    } catch {
      reply.finish(throwing: error)
    }
  }
}

package struct InferenceSession: PositionEvaluator {
  private let model: any PositionEvaluator
  package var batchSize: Int { model.batchSize }
  private let requests: AsyncStream<InferenceRequest>.Continuation

  package func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? {
    model.evaluator(for: weights).map { Self(model: $0, requests: requests) }
  }

  package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try Task.checkCancellation()
    let (replies, reply) = AsyncThrowingStream<[PositionEstimate], any Error>.makeStream(
      bufferingPolicy: .bufferingOldest(1))
    let request = InferenceRequest(inputs, model: model, reply: reply)
    return try await withTaskCancellationHandler {
      guard case .enqueued = requests.yield(request) else {
        request.abandon()
        throw SearchLimit.Expired()
      }
      for try await result in replies {
        try Task.checkCancellation()
        return result
      }
      throw CancellationError()
    } onCancel: {
      request.abandon()
    }
  }

  @concurrent
  package static func withSession<Result: Sendable>(
    using evaluator: any PositionEvaluator, parallelism: Int, priority: TaskPriority? = nil,
    operation: @Sendable (Self) async throws -> Result
  ) async throws -> Result {
    let capacity = max(1, min(4, parallelism))
    let (stream, requests) = AsyncStream<InferenceRequest>.makeStream(
      bufferingPolicy: .bufferingOldest(capacity))
    let session = Self(model: evaluator, requests: requests)
    return try await withThrowingTaskGroup(of: Void.self) { scope in
      scope.addTask {
        if let priority {
          withUnsafeCurrentTask { $0?.escalatePriority(to: priority) }
        }
        await withTaskGroup(of: Void.self) { running in
          var pending = 0
          for await request in stream {
            if pending == capacity {
              await running.next()
              pending -= 1
            }
            guard !Task.isCancelled else {
              request.abandon()
              break
            }
            running.addTask { await request.run() }
            pending += 1
          }
        }
      }
      defer {
        requests.finish()
        scope.cancelAll()
      }
      return try await operation(session)
    }
  }
}
