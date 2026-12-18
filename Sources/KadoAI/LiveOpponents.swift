package actor LiveOpponents {
  package static let shared = LiveOpponents()
  private var registrations: [(token: Int, session: InferenceSession)] = []
  private var counter = 0

  var current: InferenceSession? { registrations.last?.session }

  package func withSession<Result: Sendable>(
    _ session: InferenceSession, operation: @Sendable () async throws -> Result
  ) async rethrows -> Result {
    counter += 1
    let token = counter
    registrations.append((token, session))
    defer { registrations.removeAll { $0.token == token } }
    return try await operation()
  }
}
