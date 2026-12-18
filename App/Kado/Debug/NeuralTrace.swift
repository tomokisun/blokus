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

    static func choose(_ opponent: Opponent, in position: Position, seed: UInt64) async throws
      -> Move?
    {
      let counter = Mutex((evaluated: 0, fallback: false))
      let start = ContinuousClock.now
      let result = try await Opponent.$traceNeural.withValue({ event in
        counter.withLock { state in
          switch event {
          case .positionsEvaluated(let count): state.evaluated += count
          case .fallback: state.fallback = true
          }
        }
      }) {
        try await opponent.chooseMove(in: position, seed: seed)
      }
      let duration = milliseconds(since: start)
      let counts = counter.withLock { $0 }
      record(
        "decision seed=\(seed) level=\(opponent.level.rawValue) evaluated=\(counts.evaluated) fallback=\(counts.fallback) compute=\(duration)"
      )
      return result
    }
  }
#endif
