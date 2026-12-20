import Synchronization

private protocol InferenceWork: Sendable {
  func abandon()
  func run() async
}

private final class InferenceRequest<Output: Sendable>: InferenceWork {
  let evaluate: @Sendable () async throws -> Output
  let reply: AsyncThrowingStream<Output, any Error>.Continuation
  private enum State {
    case waiting
    case running(Task<Output, any Error>)
    case finished
  }

  private let state = Mutex(State.waiting)

  init(
    evaluate: @escaping @Sendable () async throws -> Output,
    reply: AsyncThrowingStream<Output, any Error>.Continuation
  ) {
    self.evaluate = evaluate
    self.reply = reply
  }

  func abandon() {
    let active = state.withLock { current -> Task<Output, any Error>? in
      defer { current = .finished }
      if case .running(let task) = current { return task }
      return nil
    }
    active?.cancel()
    reply.finish(throwing: CancellationError())
  }

  func run() async {
    let active = state.withLock { current -> Task<Output, any Error>? in
      guard case .waiting = current else { return nil }
      let task = Task(priority: Task.currentPriority) { [evaluate] in
        try Task.checkCancellation()
        return try await evaluate()
      }
      current = .running(task)
      return task
    }
    guard let active else { return }
    defer { state.withLock { $0 = .finished } }
    do {
      let estimates = try await withTaskCancellationHandler {
        try await active.value
      } onCancel: {
        active.cancel()
      }
      try Task.checkCancellation()
      reply.yield(estimates)
      reply.finish()
    } catch {
      reply.finish(throwing: error)
    }
  }
}

private struct InferenceQueue: Sendable {
  let requests: AsyncStream<any InferenceWork>.Continuation

  func submit<Output: Sendable>(_ evaluate: @escaping @Sendable () async throws -> Output)
    async throws -> Output
  {
    try Task.checkCancellation()
    let (replies, reply) = AsyncThrowingStream<Output, any Error>.makeStream(
      bufferingPolicy: .bufferingOldest(1))
    let request = InferenceRequest(evaluate: evaluate, reply: reply)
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
}

private struct ScheduledSpatial: SpatialEvaluator {
  let model: any SpatialEvaluator
  let queue: InferenceQueue
  var batchCounts: [Int] { model.batchCounts }

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    try await queue.submit { try await model.predict(inputs) }
  }

  func predict(_ inputs: [PositionFeatures], before deadline: ContinuousClock.Instant) async throws
    -> [[Float]]
  {
    try Task.checkCancellation()
    guard ContinuousClock.now < deadline else { throw SearchLimit.Expired() }
    return try await withThrowingTaskGroup(of: [[Float]].self) { tasks in
      tasks.addTask { try await predict(inputs) }
      tasks.addTask {
        try await Task.sleep(until: deadline, clock: .continuous)
        throw SearchLimit.Expired()
      }
      defer { tasks.cancelAll() }
      return try await tasks.next()!
    }
  }
}

package struct InferenceSession: PositionEvaluator {
  private let model: any PositionEvaluator
  private let queue: InferenceQueue
  package var batchSize: Int { model.batchSize }

  package var spatialEvaluator: (any SpatialEvaluator)? {
    model.spatialEvaluator.map { ScheduledSpatial(model: $0, queue: queue) }
  }

  package var splitSpatialEvaluator: (any SpatialEvaluator)? {
    model.splitSpatialEvaluator.map { ScheduledSpatial(model: $0, queue: queue) }
  }

  package func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? {
    model.evaluator(for: weights).map { Self(model: $0, queue: queue) }
  }

  package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try await queue.submit { try await model.evaluate(inputs) }
  }

  @concurrent
  package static func withSession<Result: Sendable>(
    using evaluator: any PositionEvaluator, parallelism: Int, priority: TaskPriority? = nil,
    operation: @Sendable (Self) async throws -> Result
  ) async throws -> Result {
    let capacity = max(1, min(4, parallelism))
    let (stream, requests) = AsyncStream<any InferenceWork>.makeStream(
      bufferingPolicy: .bufferingOldest(capacity))
    let session = Self(model: evaluator, queue: InferenceQueue(requests: requests))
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
