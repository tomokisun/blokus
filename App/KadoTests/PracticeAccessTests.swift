import StoreKit
import Testing

@testable import Kado

struct PracticeAccessTests {
  private struct LookupFailure: Error {}

  @Test func onlyAVerifiedSandboxTransactionUnlocksPracticeInRelease() async {
    #expect(await PracticeAvailability.release(online: true) { .verified(.sandbox) } == .available)
    #expect(
      await PracticeAvailability.release(online: true) { .verified(.production) } == .unavailable)
    #expect(await PracticeAvailability.release(online: true) { .verified(.xcode) } == .unavailable)
    #expect(
      await PracticeAvailability.release(online: true) { .verified(.init(rawValue: "future")) }
        == .unavailable)
    #expect(await PracticeAvailability.release(online: true) { .unverified } == .unavailable)
    #expect(
      await PracticeAvailability.release(online: true) { throw LookupFailure() } == .unavailable)
  }

  @Test func anOfflineLaunchDoesNotConsultACachedSandboxTransaction() async {
    let access = await PracticeAvailability.release(online: false) {
      Issue.record("Unexpected StoreKit request")
      return .verified(.sandbox)
    }
    #expect(access == .unavailable)
  }

  #if DEBUG
    @MainActor @Test func debugAllowsPracticeImmediatelyWithoutRequestingAStoreTransaction() {
      #expect(PracticeAccess.launch.availability == .available)
    }
  #endif
}
