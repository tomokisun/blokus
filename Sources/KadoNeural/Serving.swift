import KadoAI

extension KadoNetwork {
  @concurrent
  public func serveUntilCancelled() async throws {
    try await withOpponents(parallelism: 1) {
      let (lifetime, end) = AsyncStream<Void>.makeStream()
      defer { end.finish() }
      for await _ in lifetime {}
    }
  }

  @concurrent
  package func withOpponents<Result: Sendable>(
    parallelism: Int, operation: @Sendable () async throws -> Result
  ) async throws -> Result {
    try await InferenceSession.withSession(using: self, parallelism: parallelism) { session in
      try await LiveOpponents.shared.withSession(session, operation: operation)
    }
  }
}
