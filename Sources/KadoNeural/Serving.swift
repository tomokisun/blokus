import KadoAI

extension KadoNetwork {
  @concurrent
  public static func prepareAndServe(
    whenPoliciesReady: @Sendable () async -> Void, whenReady: @Sendable () async -> Void
  ) async throws {
    let base = try await policies(cpuOnly: false, parallelism: 1)
    try await base.withOpponents(parallelism: 1, priority: .userInitiated) {
      try Task.checkCancellation()
      await whenPoliciesReady()
      try Task.checkCancellation()
      let complete = try await base.addingSpatial(
        cpuOnly: false, parallelism: 1, spatialAsset: spatialAsset)
      try Task.checkCancellation()
      try await complete.serveUntilCancelled(whenReady: whenReady)
    }
  }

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
