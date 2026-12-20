import KadoAI
import KadoNeural
import KadoRules

enum ComputerEngine {
  @MainActor private static let startup = NetworkStartup()

  @MainActor
  static func suspend() { startup.suspend() }

  @concurrent
  static func prepare() async {
    guard !Task.isCancelled else { return }
    let session = await startup.begin()
    guard !Task.isCancelled else { return }
    _ = Position().legalMoves()
    #if DEBUG
      NeuralTrace.record("prewarm started")
    #endif
    do {
      try await KadoNetwork.prepareAndServe {
        await startup.policiesReady(session)
        #if DEBUG
          NeuralTrace.record("policy models ready")
        #endif
      } whenReady: {
        await startup.registered(session)
        #if DEBUG
          NeuralTrace.record("prewarm ready")
        #endif
      }
    } catch {
      await startup.failed(session)
      #if DEBUG
        NeuralTrace.record("prewarm stopped \(error)")
      #endif
    }
  }

  typealias Observer = @MainActor @Sendable (ThinkingSnapshot) -> Void

  @concurrent
  static func thinking(in position: Position, level: Level, seed: UInt64) async throws
    -> ThinkingSequence
  {
    if level > .strongestSearch {
      #if DEBUG
        let start = ContinuousClock.now
      #endif
      try await startup.wait(spatial: level.requiresSpatialModel)
      #if DEBUG
        NeuralTrace.record(
          "registration wait seed=\(seed) level=\(level.rawValue) ms=\(NeuralTrace.milliseconds(since:start))"
        )
      #endif
    }
    return Opponent(level: level).thinking(in: position, seed: seed)
  }

  @concurrent
  static func choose(in position: Position, level: Level, seed: UInt64, observe: Observer? = nil)
    async throws -> Move?
  {
    let events = try await thinking(in: position, level: level, seed: seed)
    #if DEBUG
      if NeuralTrace.enabled {
        let counter = NeuralTrace.Counter()
        let start = ContinuousClock.now
        let move: Move?
        do {
          move = try await Opponent.$traceNeural.withValue(counter.record) {
            try await decision(from: events, observe: observe)
          }
        } catch {
          await MotionTrace.current?.mark("interrupted", detail: "\(seed) \(level.rawValue)")
          throw error
        }
        let counts = counter.counts
        let message =
          "decision seed=\(seed) level=\(level.rawValue) evaluated=\(counts.evaluated)"
          + " fallback=\(counts.fallback) compute=\(NeuralTrace.milliseconds(since:start))"
          + " visits=\(counts.visits) capped=\(counts.capped)"
          + " created=\(counts.created) released=\(counts.released)"
        NeuralTrace.record(message)
        await MainActor.run {
          MotionTrace.current?.mark("inference", detail: message)
          MotionTrace.current?.sampleMemory()
        }
        return move
      }
    #endif
    return try await decision(from: events, observe: observe)
  }

  @MainActor
  private static func decision(from events: ThinkingSequence, observe: Observer?) async throws
    -> Move?
  {
    for try await event in events {
      try Task.checkCancellation()
      switch event {
      case .snapshot(let snapshot): observe?(snapshot)
      case .decision(let move): return move
      }
    }
    throw CancellationError()
  }
}
