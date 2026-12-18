import KadoAI
import KadoNeural
import KadoRules

enum ComputerEngine {
  @concurrent
  static func prepare() async {
    _ = Position().legalMoves()
    #if DEBUG
      NeuralTrace.record("prewarm started")
    #endif
    do {
      let network = try await KadoNetwork.prewarm()
      #if DEBUG
        NeuralTrace.record("prewarm ready")
      #endif
      try await network.serveUntilCancelled()
    } catch {
      #if DEBUG
        NeuralTrace.record("prewarm stopped \(error)")
      #endif
    }
  }

  @concurrent
  static func choose(in position: Position, level: Level, seed: UInt64) async throws -> Move? {
    let opponent = Opponent(level: level)
    #if DEBUG
      if NeuralTrace.enabled {
        return try await NeuralTrace.choose(opponent, in: position, seed: seed)
      }
    #endif
    return try await opponent.chooseMove(in: position, seed: seed)
  }
}
