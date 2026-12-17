import KadoRules

public struct MoveAnalysis: Equatable, Codable, Sendable {
  public enum Phase: String, Codable, Sendable {
    case opening, middle, endgame
  }

  public let player: Player
  public let move: Move
  public let piecesPlaced: Int
  public let legalMoveCount: Int
  public let rankPercentile: Double
  public let normalizedLoss: Double
  public let isForced: Bool
  public let matchesReplySearch: Bool?

  public var phase: Phase {
    switch piecesPlaced {
    case ..<4: .opening
    case ..<8: .middle
    default: .endgame
    }
  }

  @concurrent
  public static func analyze(_ move: Move, in position: Position) async throws -> Self {
    try Task.checkCancellation()
    guard let player = position.turn else { throw RuleViolation.gameOver }
    var validation = position
    try validation.play(move)
    let field = Evaluation(position, for: player)
    let placements = position.placements()
    var values = [Double]()
    values.reserveCapacity(placements.count)
    for (index, placement) in placements.enumerated() {
      if index.isMultiple(of: 64) { try Task.checkCancellation() }
      values.append(field.value(of: placement, skill: 1))
    }
    let chosen = placements.firstIndex { $0.move == move }!
    let piecesPlaced = Piece.allCases.count - position[player].inventory.piecesLeft
    let agreement: Bool?
    if piecesPlaced < 8, placements.count > 3 {
      let shortlist = placements.indices.sorted { values[$0] > values[$1] }.prefix(16)
      if shortlist.contains(chosen) {
        let choices = shortlist.map { Choice(placement: placements[$0], priority: values[$0]) }
        let search = ReplySearch(position: position, player: player, forecast: nil)
        let selected = try await Opponent.$serialSearch.withValue(true) {
          try await search.select(from: choices)
        }
        agreement = selected?.move == move
      } else {
        agreement = false
      }
    } else {
      agreement = nil
    }
    try Task.checkCancellation()
    return Self(
      player: player, move: move, piecesPlaced: piecesPlaced, values: values, chosen: chosen,
      matchesReplySearch: agreement)
  }

  init(
    player: Player, move: Move, piecesPlaced: Int, values: [Double], chosen: Int,
    matchesReplySearch: Bool? = nil
  ) {
    self.player = player
    self.move = move
    self.piecesPlaced = piecesPlaced
    self.matchesReplySearch = matchesReplySearch
    legalMoveCount = values.count
    let score = values[chosen]
    let best = values.max()!
    let count = Double(values.count)
    let mean = values.reduce(0, +) / count
    let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / count
    let spread = variance.squareRoot()
    isForced = values.count <= 3 || spread < 0.1
    let better = values.count { $0 > score + 1e-9 }
    rankPercentile = 1 - Double(better) / max(1, count - 1)
    normalizedLoss = spread < 0.1 ? 0 : (best - score) / spread
  }
}
