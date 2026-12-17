import Foundation
import KadoRules

public struct Opponent: Sendable {
  public let level: Level

  public init(level: Level) { self.level = level }

  @concurrent
  public func chooseMove(in position: Position, seed: UInt64) async throws -> Move? {
    try Task.checkCancellation()
    guard let player = position.turn else { return nil }
    var random = RandomStream(seed: seed)
    let style = PlayingStyle(level: level, random: &random)
    let choices = try shortlist(in: position, for: player, style: style, random: &random)
    try Task.checkCancellation()
    return try ReplySearch(position: position, player: player).select(from: choices)?.move
  }

  private func shortlist(
    in position: Position, for player: Player, style: PlayingStyle, random: inout RandomStream
  ) throws -> [Choice] {
    let field = Evaluation(position, for: player)
    var moves = position.placements()
    let count = min(moves.count, style.sampleLimit)
    var best: [Choice] = []
    best.reserveCapacity(style.width + 1)
    let opening = position[player].inventory.piecesLeft >= 19
    for index in 0..<count {
      if index.isMultiple(of: 64) { try Task.checkCancellation() }
      if count < moves.count {
        moves.swapAt(index, index + random.index(below: moves.count - index))
      }
      let move = moves[index]
      let conservative = opening && move.orientation.piece.size < 3
      let value = field.value(of: move, skill: style.skill) - (conservative ? 18 : 0)
      let priority = value - style.temperature * log(-log(random.unit()))
      if best.count == style.width, priority <= best[best.count - 1].priority { continue }
      let offset = best.firstIndex { priority > $0.priority } ?? best.count
      best.insert(Choice(placement: move, priority: priority), at: offset)
      if best.count > style.width { best.removeLast() }
    }
    return best
  }
}

struct Choice {
  let placement: Placement
  let priority: Double
}
