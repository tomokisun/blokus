import Network
import Observation
import StoreKit

enum PracticeAvailability: Equatable, Sendable {
  case unavailable, available

  enum Transaction: Sendable {
    case verified(AppStore.Environment)
    case unverified
  }

  static func release(
    online: Bool, transaction: @Sendable () async throws -> Transaction
  ) async -> Self {
    guard online, !Task.isCancelled else { return .unavailable }
    do {
      guard case .verified(.sandbox) = try await transaction(), !Task.isCancelled else {
        return .unavailable
      }
      return .available
    } catch {
      return .unavailable
    }
  }

  static func checkStore() async -> Self {
    let paths = NWPathMonitor()
    defer { paths.cancel() }
    var changes = paths.makeAsyncIterator()
    let initial = await changes.next()
    let access = await release(online: initial?.status == .satisfied) {
      guard case .verified(let purchase) = try await AppTransaction.shared else {
        return .unverified
      }
      return .verified(purchase.environment)
    }
    return paths.currentPath.status == .satisfied ? access : .unavailable
  }
}

@MainActor @Observable
final class PracticeAccess {
  #if DEBUG
    static let launch = PracticeAccess(.available)
  #else
    static let launch = PracticeAccess(check: PracticeAvailability.checkStore)
  #endif

  private(set) var availability: PracticeAvailability

  init(_ availability: PracticeAvailability) {
    self.availability = availability
  }

  private init(check: @Sendable @escaping () async -> PracticeAvailability) {
    availability = .unavailable
    Task { availability = await check() }
  }
}
