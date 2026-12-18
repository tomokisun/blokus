import KadoRules

package enum DeepLevel: String, CaseIterable, Sendable {
  case compactTree
  case tree
  case deepTree
  case guidedTree
  case doubledTree

  var usesTeacherPrior: Bool { self == .guidedTree || self == .doubledTree }
  var multiplier: Int { self == .doubledTree ? 2 : 1 }

  @concurrent
  package func chooseUsingRegisteredModel(in position: Position, seed: UInt64) async throws -> Move?
  {
    guard let evaluator = await LiveOpponents.shared.current else { throw SearchLimit.Expired() }
    return try await chooseMove(in: position, seed: seed, evaluator: evaluator)
  }

  @concurrent
  package func chooseMove(
    in position: Position, seed: UInt64, evaluator: any PositionEvaluator
  ) async throws -> Move? {
    try await select(in: position, seed: seed, evaluator: evaluator, limit: .long)
  }

  func select(
    in position: Position, seed: UInt64, evaluator: any PositionEvaluator, limit: SearchLimit,
    reports: ThinkingReports? = nil
  ) async throws -> Move? {
    try Task.checkCancellation()
    guard let player = position.turn else { return nil }
    let search = NeuralSearch(
      level: .reply16, evaluator: evaluator, position: position, player: player, limit: limit,
      reports: reports)
    let move = try await search.deepen(self, seed: seed)
    try Task.checkCancellation()
    return move
  }

  func priorScale(ply: Int) -> Double {
    guard usesTeacherPrior else { return NeuralSearch.priorScale(ply: ply) }
    switch ply {
    case ..<8: return 8.64
    case ..<16: return 0.94
    case ..<28: return 0.70
    case ..<40: return 0.77
    case ..<48: return 0.85
    case ..<64: return 0.64
    default: return 1.14
    }
  }

  func usesTree(pieces: Int) -> Bool { pieces > (self == .deepTree ? 6 : 8) }

  func proposals(pieces: Int) -> Int { self == .deepTree && usesTree(pieces: pieces) ? 24 : 16 }

  func plan(pieces: Int) -> SearchPlan {
    if pieces > 17 { return SearchPlan(width: 1, trials: 0, prior: 1) }
    if !usesTree(pieces: pieces) {
      return SearchPlan(width: 16, trials: 6 * multiplier, prior: 0.10)
    }
    if self == .deepTree {
      return SearchPlan(
        width: 4, trials: pieces > 12 ? 4 : pieces > 9 ? 8 : 16,
        prior: pieces > 13 ? 1 : pieces > 9 ? 0.45 : 0.2)
    }
    return SearchPlan(
      width: 4, trials: (pieces > 12 ? 3 : 7) * multiplier, prior: pieces > 13 ? 1 : 0.45)
  }
}

extension NeuralSearch {
  func deepen(_ tier: DeepLevel, seed: UInt64) async throws -> Move {
    let candidates = PolicyCandidate.ranked(in: position, for: player)
    var selected = candidates[0].placement.move
    guard candidates.count > 1 else { return selected }
    if Player.allCases.allSatisfy({ $0 == player || position[$0].isOut }) {
      var solver = SoloSearch(player: player, limit: limit)
      return try solver.select(
        in: position, placements: candidates.map(\.placement), reports: reports)
    }
    let plan = tier.plan(pieces: remaining)
    let width = min(candidates.count, plan.width)
    let proposals = min(candidates.count, tier.proposals(pieces: remaining))
    let tree =
      tier.usesTree(pieces: remaining)
      ? PolicyTree(search: self, width: proposals, tier: tier) : nil
    if let reports {
      let games = plan.playoutCount(startingWith: width)
      let evaluations = tree?.work ?? (2 * proposals)
      reports.budget(2 + (remaining > 19 ? 0 : evaluations + games))
      reports.rank(
        candidates.prefix(3).map { Choice(placement: $0.placement, priority: Double($0.prior)) },
        work: 1)
    }
    do {
      let priors = try await ordered(candidates, seed: seed, tier: tier)
      selected = priors[0].placement.move
      reports?.rank(priors, work: 1)
      if remaining > 19 { return selected }
      let shortlist = Array(priors.prefix(proposals))
      let ranked: [Choice]
      if let tree {
        ranked = try await tree.select(from: shortlist, best: &selected)
      } else {
        let estimates = try await values(of: shortlist, seed: seed)
        let weight = level.valueWeight(remaining: remaining)
        ranked = zip(shortlist, estimates).map { candidate, margin in
          Choice(placement: candidate.placement, priority: candidate.priority + weight * margin)
        }.sorted { $0.priority > $1.priority }
        selected = ranked[0].placement.move
        reports?.rank(ranked)
      }
      if width == 1 { return selected }
      let tournament = TournamentSearch(
        position: position, player: player, plan: plan, limit: limit, reports: reports)
      return try tournament.select(from: Array(ranked.prefix(width)), seed: seed)
    } catch is SearchLimit.Expired where !Opponent.offlineSkillCalibration {
      return selected
    }
  }
}
