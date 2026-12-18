import KadoAI
import KadoRules

enum ComputerEngine {
  @concurrent
  static func prepare() async {
    _ = Position().legalMoves()
  }

  @concurrent
  static func choose(in position: Position, level: Level, seed: UInt64) async throws -> Move? {
    try await Opponent(level: level).chooseMove(in: position, seed: seed)
  }
}
