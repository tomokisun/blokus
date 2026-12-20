import Foundation

@MainActor
final class NetworkStartup {
  private struct Observer {
    let spatial: Bool
    let channel: AsyncStream<Void>.Continuation
  }

  private enum Phase {
    case warming, policies, registered, failed

    func waiting(forSpatial spatial: Bool) -> Bool {
      switch self {
      case .warming: true
      case .policies: spatial
      case .registered, .failed: false
      }
    }
  }

  private var phase = Phase.warming
  private var session: UUID?
  private var observers: [UUID: Observer] = [:]
  struct RegistrationTimeout: Error {}

  func begin() -> UUID {
    let id = UUID()
    guard !Task.isCancelled else { return id }
    phase = .warming
    session = id
    return id
  }

  func suspend() {
    phase = .warming
    session = nil
  }

  func policiesReady(_ id: UUID) { complete(.policies, for: id) }
  func registered(_ id: UUID) { complete(.registered, for: id) }
  func failed(_ id: UUID) { complete(.failed, for: id) }

  private func complete(_ phase: Phase, for id: UUID) {
    guard session == id, !Task.isCancelled else { return }
    self.phase = phase
    for (key, observer) in observers where !phase.waiting(forSpatial: observer.spatial) {
      observer.channel.finish()
      observers[key] = nil
    }
  }

  func wait(for timeout: Duration = .seconds(2), spatial: Bool = false) async throws {
    try Task.checkCancellation()
    guard phase.waiting(forSpatial: spatial) else { return }
    let id = UUID()
    let (events, channel) = AsyncStream<Void>.makeStream()
    observers[id] = Observer(spatial: spatial, channel: channel)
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
    if phase.waiting(forSpatial: spatial) { throw RegistrationTimeout() }
  }
}
