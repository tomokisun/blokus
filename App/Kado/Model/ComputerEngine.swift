import KadoAI
import KadoNeural
import KadoRules

enum ComputerEngine {
  private static let startup = NetworkStartup()

  @concurrent
  static func prepare() async {
    await startup.begin()
    _ = Position().legalMoves()
    #if DEBUG
      NeuralTrace.record("prewarm started")
    #endif
    do {
      let network = try await KadoNetwork.prewarm()
      try await network.serveUntilCancelled {
        await startup.registered()
        #if DEBUG
          NeuralTrace.record("prewarm ready")
        #endif
      }
      await startup.begin()
    } catch {
      if Task.isCancelled { await startup.begin() } else { await startup.failed() }
      #if DEBUG
        NeuralTrace.record("prewarm stopped \(error)")
      #endif
    }
  }

  @concurrent
  static func choose(in position: Position, level: Level, seed: UInt64) async throws -> Move? {
    if level > .strongestSearch {
      #if DEBUG
        let start = ContinuousClock.now
      #endif
      try await startup.wait()
      #if DEBUG
        NeuralTrace.record(
          "registration wait seed=\(seed) level=\(level.rawValue) ms=\(NeuralTrace.milliseconds(since:start))"
        )
      #endif
    }
    let opponent = Opponent(level: level)
    #if DEBUG
      if NeuralTrace.enabled {
        return try await NeuralTrace.choose(opponent, in: position, seed: seed)
      }
    #endif
    return try await opponent.chooseMove(in: position, seed: seed)
  }
}
