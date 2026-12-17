import KadoRules

struct ReplySearch {
  let position: Position
  let player: Player
  let forecast: FinishForecast?

  func select(from choices: [Choice]) throws -> Placement? {
    guard choices.count > 1 else { return choices.first?.placement }
    var bestValue = -Double.infinity
    var best: Placement?
    let solo = Player.allCases.allSatisfy { $0 == player || position[$0].isOut }
    for choice in choices {
      try Task.checkCancellation()
      var next = position
      next.playGenerated(choice.placement)
      let value: Double
      if solo {
        var remainingNodes = 128
        value = Double(try finish(next, remainingNodes: &remainingNodes))
      } else if let forecast {
        value = 0.20 * choice.priority + (try forecast.value(from: next))
      } else {
        value = choice.priority + (try continuation(next))
      }
      if value > bestValue {
        bestValue = value
        best = choice.placement
      }
    }
    return best
  }

  private func continuation(_ afterPlacement: Position) throws -> Double {
    var next = afterPlacement
    var resistance = 0.0
    let own = afterPlacement[player]
    if own.isOut { return 0 }
    while let opponent = next.turn, opponent != player, !next[player].isOut {
      let reply = try Choice.reply(in: next, for: opponent)
      resistance += reply.priority
      next.playGenerated(reply.placement)
    }
    guard next.turn == player else { return -12 - 0.10 * resistance }
    let before = Influence(corners: own.openCorners, blocked: afterPlacement.occupied | own.edges)
    let after = Influence(corners: next[player].openCorners, blocked: next.occupied | own.edges)
    let followUp = try Choice.reply(in: next, for: player)
    return 0.55 * followUp.priority + 0.65 * (after.potential - before.potential) - 0.10
      * resistance
  }

  private func finish(_ node: Position, remainingNodes: inout Int) throws -> Int {
    var best = node[player].score
    guard !node.isFinished, remainingNodes > 0 else { return best }
    try Task.checkCancellation()
    for placement in node.placements() {
      remainingNodes -= 1
      var child = node
      child.playGenerated(placement)
      best = max(best, try finish(child, remainingNodes: &remainingNodes))
      if remainingNodes == 0 || best == 20 { break }
    }
    return best
  }
}

extension Choice {
  static func reply(in position: Position, for player: Player, noise: () -> Double = { 0 }) throws
    -> Choice
  {
    try Task.checkCancellation()
    let field = Evaluation(position, for: player)
    var value = -Double.infinity
    var best: Placement?
    for placement in position.placements() {
      let score = field.value(of: placement, skill: 1) + noise()
      if score > value {
        best = placement
        value = score
      }
    }
    return Choice(placement: best!, priority: value)
  }
}
