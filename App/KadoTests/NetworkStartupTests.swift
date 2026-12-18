import Testing

@testable import Kado

struct NetworkStartupTests {
  @Test func registeringTheNetworkReleasesWaitingOpeningsAndFutureTurns() async throws {
    let startup = NetworkStartup()
    let earlier = Task { try await startup.wait() }
    await startup.registered()
    try await earlier.value
    try await startup.wait(for: .zero)
    await startup.begin()
    await #expect(throws: NetworkStartup.RegistrationTimeout.self) {
      try await startup.wait(for: .milliseconds(15))
    }
    await startup.failed()
    try await startup.wait(for: .zero)
  }

  @Test func cancellingOneOpeningDoesNotStopTheSharedLaunchTask() async throws {
    let startup = NetworkStartup()
    let attempt = Task { try await startup.wait() }
    attempt.cancel()
    await #expect(throws: CancellationError.self) { try await attempt.value }
    await startup.registered()
    try await startup.wait()
  }
}
