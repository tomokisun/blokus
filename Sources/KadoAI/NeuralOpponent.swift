import KadoRules

package enum NeuralLevel: String, CaseIterable, Codable, Sendable {
  case forecast
  case guided
  case lookahead
}

package struct NeuralOpponent: Sendable {
  package let level: NeuralLevel
  private let evaluator: any PositionEvaluator

  package init(level: NeuralLevel, evaluator: any PositionEvaluator) {
    self.level = level
    self.evaluator = evaluator
  }

  @concurrent
  package func chooseMove(in position: Position, seed: UInt64) async throws -> Move? {
    try await chooseMove(
      in: position, seed: seed, limit: SearchLimit.live)
  }

  func chooseMove(in position: Position, seed: UInt64, limit: SearchLimit) async throws -> Move? {
    try Task.checkCancellation()
    guard let player = position.turn else { return nil }
    let search = NeuralSearch(
      level: level, evaluator: evaluator, position: position, player: player, limit: limit)
    let move = try await search.select(seed: seed)
    try Task.checkCancellation()
    return move
  }
}

private struct NeuralSearch {
  let level: NeuralLevel
  let evaluator: any PositionEvaluator
  let position: Position
  let player: Player
  let limit: SearchLimit

  var remaining: Int { position[player].inventory.piecesLeft }

  func select(seed: UInt64) async throws -> Move {
    let candidates = PolicyCandidate.ranked(in: position, for: player)
    var selected = candidates[0].placement.move
    guard candidates.count > 1 else { return selected }
    if Player.allCases.allSatisfy({ $0 == player || position[$0].isOut }) {
      var solver = SoloSearch(player: player, limit: limit)
      return try solver.select(in: position, placements: candidates.map(\.placement))
    }
    do {
      let plan = SearchPlan(level: 24, pieces: remaining)
      let width = plan.candidates(for: candidates.count)
      let proposals = level == .lookahead ? 16 : 8
      let ceiling = candidates.count > 640 ? 4 : max(width, proposals)
      let priors = try await ordered(candidates, seed: seed)
      selected = priors[0].placement.move
      if remaining > 19 { return selected }
      let shortlist = Array(priors.prefix(ceiling))
      let estimates = try await values(of: shortlist, seed: seed)
      let weight: Double =
        level == .forecast ? 1.2 : remaining > 13 ? 1.0 : remaining > 9 ? 0.65 : 0.25
      let ranked = zip(shortlist, estimates).map { candidate, margin in
        Choice(placement: candidate.placement, priority: candidate.priority + weight * margin)
      }.sorted { $0.priority > $1.priority }
      selected = ranked[0].placement.move
      if level == .forecast || width == 1 { return selected }
      let tournament = TournamentSearch(
        position: position, player: player, plan: plan, limit: limit)
      return try tournament.select(from: Array(ranked.prefix(width)), seed: seed)
    } catch is SearchLimit.Expired {
      return selected
    }
  }

  private func ordered(_ candidates: [PolicyCandidate], seed: UInt64) async throws -> [Choice] {
    try limit.check()
    let input = PositionFeatures(position, perspective: BoardPerspective(player))
    let prediction = try await evaluator.evaluate([input])
    try limit.check()
    guard let root = prediction.first else { throw NeuralEvaluationError.wrongBatchSize }
    let encoding = PolicyEncoding(position, for: player)
    var random = RandomStream(seed: seed)
    let scale = max(0.65, Self.priorScale(ply: Int((input.context[50] * 84).rounded())))
    let strength = level == .forecast ? 1.0 : 0.55
    return candidates.prefix(PolicyEncoding.candidates).map { candidate in
      let residual = root.residual(candidate.placement, policy: encoding)
      let value = Double(candidate.prior) + strength * residual / scale + 0.11 * random.gumbel()
      return Choice(placement: candidate.placement, priority: value)
    }.sorted { $0.priority > $1.priority }
  }

  static func priorScale(ply: Int) -> Double {
    switch ply {
    case ..<16: 9
    case ..<28: 2
    case ..<40: 1
    case ..<48: 0.8
    case ..<56: 0.65
    case ..<64: 0.8
    default: 1.5
    }
  }

  private func values(of candidates: [Choice], seed: UInt64) async throws -> [Double] {
    var positions = candidates.map { choice in
      var child = position
      child.playGenerated(choice.placement)
      return child
    }
    let immediate = try await margins(positions)
    if level == .guided { return immediate }
    for index in positions.indices {
      var random = RandomStream(seed: seed)
      while let mover = positions[index].turn, mover != player, !positions[index][player].isOut {
        try reply(in: &positions[index], mover: mover, random: &random)
      }
    }
    let continuation = try await margins(positions)
    return zip(immediate, continuation).map { 0.35 * $0 + 0.65 * $1 }
  }

  private func reply(in node: inout Position, mover: Player, random: inout RandomStream) throws {
    try limit.check()
    let field = Territory(node, for: mover)
    let moves = node.placements()
    var best = moves[0]
    var score = -Double.infinity
    for (index, move) in moves.enumerated() {
      if index.isMultiple(of: 128) { try limit.check() }
      let value = field.value(of: move) + 0.11 * random.gumbel()
      if value > score {
        best = move
        score = value
      }
    }
    node.playGenerated(best)
  }

  private func margins(_ nodes: [Position]) async throws -> [Double] {
    var values = Array(repeating: 0.0, count: nodes.count)
    var inputs = [PositionFeatures]()
    var indices = [Int]()
    for (index, child) in nodes.enumerated() {
      try limit.check()
      if let next = child.turn {
        inputs.append(PositionFeatures(child, perspective: BoardPerspective(next)))
        indices.append(index)
      } else if let scores = child.finalScores {
        let total = Player.allCases.reduce(0) { $0 + scores[$1] }
        values[index] = Double(scores[player]) - Double(total) / 4
      }
    }
    for start in stride(from: 0, to: inputs.count, by: 8) {
      try limit.check()
      let end = min(start + 8, inputs.count)
      let estimates = try await evaluator.evaluate(Array(inputs[start..<end]))
      try limit.check()
      guard estimates.count == end - start else { throw NeuralEvaluationError.wrongBatchSize }
      for (offset, estimate) in estimates.enumerated() {
        let index = indices[start + offset]
        values[index] = estimate.margin(for: player, relativeTo: nodes[index].turn!)
      }
    }
    return values
  }
}

private enum NeuralEvaluationError: Error {
  case wrongBatchSize
}
