#if DEBUG
  import Foundation
  import KadoAI
  import KadoRules
  import OSLog
  import Synchronization

  enum NeuralTrace {
    private static let logger = Logger(subsystem: "Kado", category: "Neural")
    private static let origin = ContinuousClock.now
    static let enabled = !Set(ProcessInfo.processInfo.arguments).isDisjoint(with: [
      "-neural-table", "-long-think-table", "-mixed-long-table", "-engine-trace",
    ])

    static func milliseconds(since start: ContinuousClock.Instant) -> Double {
      let elapsed = start.duration(to: .now).components
      return Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15
    }

    static func record(_ event: @autoclosure () -> String) {
      guard enabled else { return }
      let message = event()
      logger.notice(
        "\(milliseconds(since: origin), privacy: .public) ms \(message, privacy: .public)")
    }

    final class Counter: Sendable {
      private let storage = Mutex((evaluated: 0, fallback: false))
      var counts: (evaluated: Int, fallback: Bool) { storage.withLock { $0 } }

      func record(_ event: Opponent.NeuralEvent) {
        storage.withLock { state in
          switch event {
          case .positionsEvaluated(let count): state.evaluated += count
          case .fallback: state.fallback = true
          }
        }
      }
    }
  }
#endif
