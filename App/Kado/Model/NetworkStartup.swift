import Foundation

actor NetworkStartup {
  private enum Phase { case warming, registered, failed }
  private var phase = Phase.warming
  private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]
  struct RegistrationTimeout: Error {}

  func begin() { phase = .warming }
  func registered() { complete(.registered) }
  func failed() { complete(.failed) }

  private func complete(_ phase: Phase) {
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
