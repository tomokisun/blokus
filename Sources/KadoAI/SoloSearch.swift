import KadoRules

struct SoloSearch {
  let player: Player
  let limit: SearchLimit
  private var remaining = 4_096
  private var reports: ThinkingReports?
  private var lastReport = 4_096
  private var branchScore = Int.min
  private var highScore = Int.min
  private var firstMove: Move?

  init(player: Player, limit: SearchLimit) {
    self.player = player
    self.limit = limit
  }

  mutating func select(
    in position: Position, placements: [Placement], reports: ThinkingReports? = nil
  ) throws -> Move {
    self.reports = reports
    reports?.budget(remaining)
    do {
      for placement in ordered(placements) {
        branchScore = Int.min
        try visit(placement, in: position, first: placement.move)
        if complete { break }
      }
    } catch is SearchLimit.Expired {
      return firstMove ?? placements[0].move
    }
    return firstMove ?? placements[0].move
  }

  private var complete: Bool { remaining == 0 || highScore == 20 }

  private func ordered(_ placements: [Placement]) -> [Placement] {
    placements.sorted { $0.orientation.piece.size > $1.orientation.piece.size }
  }

  private mutating func visit(_ move: Placement, in position: Position, first: Move) throws {
    try limit.check()
    remaining -= 1
    var child = position
    child.playGenerated(move)
    let score = child[player].score
    if let reports, score > branchScore || lastReport - remaining >= 64 {
      branchScore = max(score, branchScore)
      reports.scored(first, value: Double(branchScore), work: lastReport - remaining)
      lastReport = remaining
    }
    if score > highScore {
      highScore = score
      firstMove = first
    }
    guard !complete, !child.isFinished else { return }
    if highScore == 15 && !child[player].inventory.contains(.monomino) { return }
    for placement in ordered(child.placements()) {
      try visit(placement, in: child, first: first)
      if complete { break }
    }
  }
}
