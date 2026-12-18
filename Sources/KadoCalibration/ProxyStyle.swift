import KadoAI
import KadoMatchmaking
import KadoRules

enum ProxyStyle: String, CaseIterable, Sendable, Codable {
  case ladder, lapses, largePieces, cautiousOpening

  func move(in position: Position, seat: Player, level: Level, gameSeed: UInt64, seed: UInt64)
    async throws -> Move
  {
    let turn = Piece.allCases.count - position[seat].inventory.piecesLeft
    if self == .lapses {
      var stream = RandomStream(seed: gameSeed ^ 0x622b_eb09_1c78_71e3)
      let start = 1 + stream.index(below: 8)
      if stream.index(below: 2) == 0, (start...start + 1).contains(turn) {
        let target = level.elo - 320
        let lower = Level.allCases.min { abs($0.elo - target) < abs($1.elo - target) }!
        return try await Self.choose(lower, in: position, seed: seed)
      }
    }
    let first = try await Self.choose(level, in: position, seed: seed)
    let alternateSeed = seed ^ 0x2179_50e1_923c_672b
    if self == .largePieces, turn < 10, first.piece.size < 5 {
      let second = try await Self.choose(level, in: position, seed: alternateSeed)
      return second.piece.size > first.piece.size ? second : first
    }
    if self == .cautiousOpening, turn < 4 {
      let second = try await Self.choose(level, in: position, seed: alternateSeed)
      func distance(_ move: Move) -> Int {
        move.cells.map { abs($0.row - seat.start.row) + abs($0.column - seat.start.column) }.max()!
      }
      return distance(second) < distance(first) ? second : first
    }
    return first
  }

  private static func choose(_ level: Level, in position: Position, seed: UInt64) async throws
    -> Move
  {
    guard let move = try await Opponent(level: level).chooseMove(in: position, seed: seed) else {
      throw CalibrationError.missingMove
    }
    return move
  }
}
