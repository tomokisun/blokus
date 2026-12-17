import KadoRules

package enum NeuralLevel: String, CaseIterable, Codable, Sendable {
  case forecast
  case guided
  case lookahead
  case line
  case selective
  case beam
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
    try await chooseMove(in: position, seed: seed, limit: .live)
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

  private var compact: Bool { level == .selective || level == .beam }

  private var valueWeight: Double {
    switch level {
    case .forecast: 1.2
    case .selective, .beam: remaining > 13 ? 2.4 : remaining > 9 ? 1.6 : 0.65
    case .guided, .lookahead, .line: remaining > 13 ? 1.0 : remaining > 9 ? 0.65 : 0.25
    }
  }

  func select(seed: UInt64) async throws -> Move {
    let candidates = PolicyCandidate.ranked(in: position, for: player)
    var selected = candidates[0].placement.move
    guard candidates.count > 1 else { return selected }
    if Player.allCases.allSatisfy({ $0 == player || position[$0].isOut }) {
      var solver = SoloSearch(player: player, limit: limit)
      return try solver.select(in: position, placements: candidates.map(\.placement))
    }
    do {
      let plan =
        compact ? SearchPlan(compactRaceWith: remaining) : SearchPlan(level: 24, pieces: remaining)
      let width = plan.candidates(for: candidates.count)
      let proposals = level == .lookahead ? 16 : 8
      let useLine = level == .line && remaining > 10
      let ceiling = candidates.count > 640 ? 4 : useLine ? 8 : max(width, proposals)
      let priors = try await ordered(candidates, seed: seed)
      selected = priors[0].placement.move
      if remaining > 19 { return selected }
      let shortlist = Array(priors.prefix(ceiling))
      let estimates = try await values(of: shortlist, seed: seed)
      let weight = valueWeight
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
    let prediction = try await infer([input])
    return ordered(candidates, at: position, mover: player, prediction: prediction[0], seed: seed)
  }

  private func ordered(
    _ candidates: [PolicyCandidate], at node: Position, mover: Player,
    prediction root: PositionEstimate, seed: UInt64
  ) -> [Choice] {
    let encoding = PolicyEncoding(node, for: mover)
    var random = RandomStream(seed: seed)
    let ply = Player.allCases.reduce(84) { $0 - node[$1].inventory.piecesLeft }
    let scale = Self.priorScale(ply: ply)
    let strength = level == .forecast ? 1.0 : level == .line ? 0.35 : 0.55
    return candidates.prefix(PolicyEncoding.candidates).map { candidate in
      let residual = root.residual(candidate.placement, policy: encoding)
      let value = Double(candidate.prior) + strength * residual / scale + 0.11 * random.gumbel()
      return Choice(placement: candidate.placement, priority: value)
    }.sorted { $0.priority > $1.priority }
  }

  static func priorScale(ply: Int) -> Double {
    switch ply {
    case ..<16: 9
    case ..<28: 1
    case ..<48: 0.9
    case ..<56: 0.6
    case ..<64: 0.9
    default: 1.5
    }
  }

  private func values(of candidates: [Choice], seed: UInt64) async throws -> [Double] {
    var positions = candidates.map { choice in
      var child = position
      child.playGenerated(choice.placement)
      return child
    }
    if level == .line && remaining > 10 {
      return try await principalLines(positions, seed: seed)
    }
    let immediate = try await margins(positions)
    if level == .guided || level == .line { return immediate }
    for index in positions.indices {
      var random = RandomStream(seed: seed)
      while let mover = positions[index].turn, mover != player, !positions[index][player].isOut {
        try reply(in: &positions[index], mover: mover, random: &random)
      }
    }
    if level == .beam && remaining >= 11 {
      return try await bestContinuations(positions, immediate: immediate, seed: seed)
    }
    let continuation = try await margins(positions)
    let first = compact ? 0.55 : 0.35
    return zip(immediate, continuation).map { first * $0 + (1 - first) * $1 }
  }

  private func bestContinuations(_ nodes: [Position], immediate: [Double], seed: UInt64)
    async throws -> [Double]
  {
    let predictions = try await evaluate(nodes)
    var scores = zip(nodes, predictions).map { margin($0, estimate: $1) }
    var children = [Position]()
    var parents = [Int]()
    for index in nodes.indices {
      let node = nodes[index]
      guard node.turn == player, let estimate = predictions[index] else { continue }
      try limit.check()
      let candidates = PolicyCandidate.ranked(in: node, for: player)
      let ordered = ordered(candidates, at: node, mover: player, prediction: estimate, seed: seed)
      for choice in ordered.prefix(2) {
        var child = node
        child.playGenerated(choice.placement)
        children.append(child)
        parents.append(index)
      }
    }
    var best = Array(repeating: -Double.infinity, count: nodes.count)
    let values = try await margins(children)
    for (index, value) in zip(parents, values) {
      best[index] = max(best[index], value)
    }
    for index in scores.indices {
      let followUp = best[index].isFinite ? best[index] : scores[index]
      scores[index] = 0.25 * immediate[index] + 0.3 * scores[index] + 0.45 * followUp
    }
    return scores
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

  private func principalLines(_ starts: [Position], seed: UInt64) async throws -> [Double] {
    var nodes = starts
    var random = RandomStream(seed: seed)
    var scores = Array(repeating: 0.0, count: nodes.count)
    let depth = remaining > 14 ? 4 : 8
    for ply in 0..<depth {
      let predictions = try await evaluate(nodes)
      let step = random.next()
      for index in nodes.indices {
        let node = nodes[index]
        let forecast = margin(node, estimate: predictions[index])
        scores[index] = ply == 0 ? forecast : 0.60 * scores[index] + 0.40 * forecast
        if ply + 1 == depth || node[player].isOut { continue }
        guard let mover = node.turn, let estimate = predictions[index] else { continue }
        try limit.check()
        let choices = PolicyCandidate.ranked(in: node, for: mover)
        let line = ordered(choices, at: node, mover: mover, prediction: estimate, seed: step)
        nodes[index].playGenerated(line[0].placement)
      }
    }
    return scores
  }

  private func margins(_ nodes: [Position]) async throws -> [Double] {
    let predictions = try await evaluate(nodes)
    return zip(nodes, predictions).map { margin($0, estimate: $1) }
  }

  private func margin(_ node: Position, estimate: PositionEstimate?) -> Double {
    if let next = node.turn, let estimate {
      return estimate.margin(for: player, relativeTo: next)
    }
    let scores = node.finalScores!
    let total = Player.allCases.reduce(0) { $0 + scores[$1] }
    return Double(scores[player]) - Double(total) / 4
  }

  private func infer(_ features: [PositionFeatures]) async throws -> [PositionEstimate] {
    try limit.check()
    if let deadline = limit.deadline, ContinuousClock.now.duration(to: deadline) < .milliseconds(55)
    {
      throw SearchLimit.Expired()
    }
    let predictions = try await evaluator.evaluate(features)
    try limit.check()
    guard predictions.count == features.count else { throw NeuralEvaluationError.wrongBatchSize }
    return predictions
  }

  private func evaluate(_ nodes: [Position]) async throws -> [PositionEstimate?] {
    var values = [PositionEstimate?](repeating: nil, count: nodes.count)
    var inputs = [PositionFeatures]()
    var indices = [Int]()
    for (index, child) in nodes.enumerated() {
      try limit.check()
      if let next = child.turn {
        inputs.append(PositionFeatures(child, perspective: BoardPerspective(next)))
        indices.append(index)
      }
    }
    for start in stride(from: 0, to: inputs.count, by: 8) {
      let end = min(start + 8, inputs.count)
      let estimates = try await infer(Array(inputs[start..<end]))
      for (offset, estimate) in estimates.enumerated() {
        let index = indices[start + offset]
        values[index] = estimate
      }
    }
    return values
  }
}

private enum NeuralEvaluationError: Error {
  case wrongBatchSize
}
