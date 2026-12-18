import KadoRules

struct ReplySearch: Sendable {
  private static let concurrentReplies = 6

  let position: Position
  let player: Player
  let forecast: FinishForecast?

  func prefers(_ index: Int, among choices: [Choice], deadline: ContinuousClock.Instant?) throws
    -> Bool
  {
    try MoveAnalysis.checkBudget(deadline)
    let solo = Player.allCases.allSatisfy { $0 == player || position[$0].isOut }
    let target = try value(of: choices[index], solo: solo)
    for other in choices.indices where other != index {
      try MoveAnalysis.checkBudget(deadline)
      let score = try value(of: choices[other], solo: solo)
      if score > target || (score == target && other < index) { return false }
    }
    return true
  }

  func select(from choices: [Choice], parallel: Bool = true, reports: ThinkingReports? = nil)
    async throws -> Placement?
  {
    guard choices.count > 1 else { return choices.first?.placement }
    let solo = Player.allCases.allSatisfy { $0 == player || position[$0].isOut }
    let values: [Double]
    if parallel && choices.count >= 8 {
      values = try await parallelValues(for: choices, solo: solo, reports: reports)
    } else {
      values = try choices.map {
        let score = try value(of: $0, solo: solo)
        reports?.scored($0.placement.move, value: score)
        return score
      }
    }
    var best = 0
    for index in values.indices.dropFirst() where values[index] > values[best] {
      best = index
    }
    if let reports {
      let order = values.indices.sorted { values[$0] > values[$1] }
      reports.rank(
        order.prefix(3).map { Choice(placement: choices[$0].placement, priority: values[$0]) })
    }
    return choices[best].placement
  }

  private func parallelValues(for choices: [Choice], solo: Bool, reports: ThinkingReports?)
    async throws -> [Double]
  {
    try await withThrowingTaskGroup(of: (Int, Double).self) { group in
      var values = Array(repeating: 0.0, count: choices.count)
      func record(_ index: Int, _ score: Double) {
        values[index] = score
        reports?.scored(choices[index].placement.move, value: score)
      }
      for (index, choice) in choices.enumerated() {
        if index >= Self.concurrentReplies, let (finished, score) = try await group.next() {
          record(finished, score)
        }
        group.addTask { (index, try value(of: choice, solo: solo)) }
      }
      for try await (index, score) in group { record(index, score) }
      return values
    }
  }

  private func value(of choice: Choice, solo: Bool) throws -> Double {
    try Task.checkCancellation()
    var next = position
    next.playGenerated(choice.placement)
    if solo {
      var remainingNodes = 128
      return Double(try finish(next, remainingNodes: &remainingNodes))
    }
    if let forecast {
      return 0.20 * choice.priority + (try forecast.value(from: next))
    }
    return choice.priority + (try continuation(next))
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
