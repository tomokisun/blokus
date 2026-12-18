import KadoAI
import KadoNeural
import KadoRules

enum ComputerEngine {
  @concurrent
  static func prepare() async {
    _ = Position().legalMoves()
    guard let network = try? await KadoNetwork.prewarm() else { return }
    try? await network.serveUntilCancelled()
  }

  @concurrent
  static func choose(in position: Position, level: Level, seed: UInt64) async throws -> Move? {
    try await Opponent(level: level).chooseMove(in: position, seed: seed)
  }
}
