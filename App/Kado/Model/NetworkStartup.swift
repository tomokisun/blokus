import Foundation

@MainActor
final class NetworkStartup {
  private enum Phase { case warming, registered, failed }
  private var phase = Phase.warming
  private var session: UUID?
  private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]
  struct RegistrationTimeout: Error {}

  func begin() -> UUID {
    let id = UUID()
    phase = .warming
    session = id
    return id
  }

  func suspend() {
    phase = .warming
    session = nil
  }

  func registered(_ id: UUID) { complete(.registered, for: id) }
  func failed(_ id: UUID) { complete(.failed, for: id) }

  private func complete(_ phase: Phase, for id: UUID) {
    guard session == id, !Task.isCancelled else { return }
    self.phase = phase
    for observer in observers.values { observer.finish() }
    observers.removeAll()
  }

  func wait(for timeout: Duration = .seconds(2)) async throws {
    try Task.checkCancellation()
    guard phase == .warming else { return }
    let id = UUID()
    let (events, channel) = AsyncStream<Void>.makeStream()
    observers[id] = channel
    let expiry = Task {
      try await Task.sleep(for: timeout)
      channel.finish()
    }
    defer {
      expiry.cancel()
      observers[id] = nil
    }
    for await _ in events {}
    try Task.checkCancellation()
    if phase == .warming { throw RegistrationTimeout() }
  }
}
