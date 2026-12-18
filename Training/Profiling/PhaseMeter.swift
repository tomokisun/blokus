import Darwin
import os
import Synchronization

package final class PhaseMeter: Sendable {
  @TaskLocal package static var current: PhaseMeter?
  private static let log = OSLog(subsystem: "KadoTraining", category: .pointsOfInterest)
  private let id = OSSignpostID(log: PhaseMeter.log)
  private struct State {
    var totals = Array(repeating: UInt64(0), count: 6)
    var nested: UInt64 = 0
  }
  private let state = Mutex(State())

  package init() {}

  package enum Phase: Int {
    case moves, evaluation, playouts, encoding, inference
  }

  package struct Span {
    let owner: PhaseMeter
    let phase: Phase
    let name: StaticString
    let nested: UInt64
    let started: UInt64

    package func finish() {
      let duration = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - started
      owner.state.withLock { state in
        let exclusive = duration - (state.nested - nested)
        state.totals[phase.rawValue] += exclusive
        state.nested += exclusive
      }
      os_signpost(.end, log: PhaseMeter.log, name: name, signpostID: owner.id)
    }
  }

  package static func start(_ phase: Phase, _ name: StaticString) -> Span? {
    guard let owner = current else { return nil }
    let nested = owner.state.withLock { $0.nested }
    os_signpost(.begin, log: log, name: name, signpostID: owner.id)
    return Span(owner: owner, phase: phase, name: name, nested: nested,
                started: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
  }

  package func queued(_ ns: UInt64) { state.withLock { $0.totals[5] += ns } }
  package func read() -> [UInt64] { state.withLock { $0.totals } }
}
