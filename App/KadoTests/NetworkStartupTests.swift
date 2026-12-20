import Testing

@testable import Kado

@MainActor
struct NetworkStartupTests {
  @Test func registeringTheNetworkReleasesWaitingOpeningsAndFutureTurns() async throws {
    let startup = NetworkStartup()
    let first = startup.begin()
    let earlier = Task { try await startup.wait() }
    startup.registered(first)
    try await earlier.value
    try await startup.wait(for: .zero)
    let next = startup.begin()
    await #expect(throws: NetworkStartup.RegistrationTimeout.self) {
      try await startup.wait(for: .milliseconds(15))
    }
    startup.failed(next)
    try await startup.wait(for: .zero)
  }

  @Test func onlySpatialPlayersWaitForTheExtraLanes() async throws {
    let startup = NetworkStartup()
    let session = startup.begin()
    let first = Task { try await startup.wait() }
    let second = Task { try await startup.wait(spatial: true) }
    await Task.yield()
    startup.policiesReady(session)
    try await first.value
    try await startup.wait(for: .zero)
    await #expect(throws: NetworkStartup.RegistrationTimeout.self) {
      try await startup.wait(for: .zero, spatial: true)
    }
    startup.registered(session)
    try await second.value
    try await startup.wait(for: .zero, spatial: true)
  }

  @Test func cancellingOneOpeningDoesNotStopTheSharedLaunchTask() async throws {
    let startup = NetworkStartup()
    let first = startup.begin()
    let attempt = Task { try await startup.wait() }
    attempt.cancel()
    await #expect(throws: CancellationError.self) { try await attempt.value }
    startup.registered(first)
    try await startup.wait()
  }

  @Test func backgroundingInvalidatesBothLateSuccessAndLateFailureFromThePreviousRun() async throws
  {
    let startup = NetworkStartup()
    let initial = startup.begin()
    startup.registered(initial)
    startup.suspend()
    await #expect(throws: NetworkStartup.RegistrationTimeout.self) {
      try await startup.wait(for: .zero)
    }
    let current = startup.begin()
    startup.policiesReady(initial)
    startup.registered(initial)
    startup.failed(initial)
    await #expect(throws: NetworkStartup.RegistrationTimeout.self) {
      try await startup.wait(for: .zero)
    }
    startup.registered(current)
    try await startup.wait(for: .zero)
  }
}
