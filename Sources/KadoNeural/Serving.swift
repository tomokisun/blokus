import KadoAI

extension KadoNetwork {
  @concurrent
  public func serveUntilCancelled(whenReady: @Sendable () async -> Void = {}) async throws {
    try await withOpponents(parallelism: 1, priority: .userInitiated) {
      try Task.checkCancellation()
      await whenReady()
      let (lifetime, end) = AsyncStream<Void>.makeStream()
      defer { end.finish() }
      for await _ in lifetime {}
    }
  }

  @concurrent
  package func withOpponents<Result: Sendable>(
    parallelism: Int, priority: TaskPriority? = nil, operation: @Sendable () async throws -> Result
  ) async throws -> Result {
    try await InferenceSession.withSession(
      using: self, parallelism: parallelism, priority: priority
    ) { session in
      try await LiveOpponents.shared.withSession(session, operation: operation)
    }
  }
}
