import KadoRules

public struct MoveAnalysis: Equatable, Codable, Sendable {
  public enum AnalysisError: Error, Equatable {
    case deadlineExceeded
  }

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
  public static func analyze(
    _ move: Move, in position: Position,
    until deadline: ContinuousClock.Instant? = .now.advanced(by: .milliseconds(150))
  ) async throws -> Self {
    try checkBudget(deadline)
    guard let player = position.turn else { throw RuleViolation.gameOver }
    var validation = position
    try validation.play(move)
    let field = Evaluation(position, for: player)
    let placements = position.placements()
    var values = [Double]()
    values.reserveCapacity(placements.count)
    for (index, placement) in placements.enumerated() {
      if index.isMultiple(of: 64) { try checkBudget(deadline) }
      values.append(field.value(of: placement, skill: 1))
    }
    let chosen = placements.firstIndex { $0.move == move }!
    let piecesPlaced = Piece.allCases.count - position[player].inventory.piecesLeft
    let agreement =
      piecesPlaced < 8 && placements.count > 3
      ? try ReplySearch(position: position, player: player, forecast: nil)
        .matches(chosen, placements: placements, values: values, deadline: deadline) : nil
    let analysis = Self(
      player: player, move: move, piecesPlaced: piecesPlaced, values: values, chosen: chosen,
      matchesReplySearch: agreement)
    try checkBudget(deadline)
    return analysis
  }

  static func checkBudget(_ deadline: ContinuousClock.Instant?) throws {
    try Task.checkCancellation()
    if let deadline, .now >= deadline { throw AnalysisError.deadlineExceeded }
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

extension ReplySearch {
  fileprivate func matches(
    _ chosen: Int, placements: [Placement], values: [Double], deadline: ContinuousClock.Instant?
  ) throws -> Bool {
    let width = min(16, max(4, 4096 / placements.count))
    var candidates = [Int]()
    candidates.reserveCapacity(width + 1)
    for index in values.indices {
      if candidates.count == width, values[index] <= values[candidates[width - 1]] { continue }
      let rank = candidates.firstIndex { values[index] > values[$0] } ?? candidates.count
      candidates.insert(index, at: rank)
      if candidates.count > width { candidates.removeLast() }
    }
    guard let index = candidates.firstIndex(of: chosen) else { return false }
    let choices = candidates.map { Choice(placement: placements[$0], priority: values[$0]) }
    return try prefers(index, among: choices, deadline: deadline)
  }
}
