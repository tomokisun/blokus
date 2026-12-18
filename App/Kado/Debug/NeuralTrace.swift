#if DEBUG
  import Foundation
  import KadoAI
  import KadoRules
  import OSLog
  import Synchronization

  enum NeuralTrace {
    private static let logger = Logger(subsystem: "Kado", category: "Neural")
    private static let origin = ContinuousClock.now
    static let enabled = ProcessInfo.processInfo.arguments.contains("-neural-table")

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

    static func choose(_ opponent: Opponent, in position: Position, seed: UInt64) async throws
      -> Move?
    {
      let counter = Counter()
      let start = ContinuousClock.now
      let result = try await Opponent.$traceNeural.withValue(counter.record) {
        try await opponent.chooseMove(in: position, seed: seed)
      }
      let duration = milliseconds(since: start)
      let counts = counter.counts
      record(
        "decision seed=\(seed) level=\(opponent.level.rawValue) evaluated=\(counts.evaluated) fallback=\(counts.fallback) compute=\(duration)"
      )
      return result
    }
  }
#endif
