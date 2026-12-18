import KadoRules

package enum DeepLevel: String, CaseIterable, Sendable {
  case breadth
  case finish
  case anticipate
  case followup
  case principal
  case horizon
  case tree
  case compactTree
  case deepTree
  case trajectory
  case opening

  package static let moveBudget = Duration.seconds(10)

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
    let limit = SearchLimit(deadline: .now + Self.moveBudget)
    return try await select(in: position, seed: seed, evaluator: evaluator, limit: limit)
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
    if self == .opening {
      if let move = OpeningBook.select(in: position, for: player, reports: reports) { return move }
      return try await search.select(seed: seed)
    }
    let move = try await search.deepen(self, seed: seed)
    try Task.checkCancellation()
    return move
  }

  func plan(pieces: Int) -> SearchPlan {
    if pieces > 17 { return SearchPlan(width: 1, trials: 0, prior: 1) }
    switch self {
    case .breadth, .anticipate, .followup, .opening:
      return SearchPlan(
        width: pieces > 13 ? 6 : 12, trials: pieces > 12 ? 1 : pieces > 9 ? 2 : 4,
        prior: pieces > 13 ? 1 : pieces > 9 ? 0.5 : 0.15)
    case .deepTree where pieces > 6:
      return SearchPlan(
        width: 4, trials: pieces > 12 ? 4 : pieces > 9 ? 8 : 16,
        prior: pieces > 13 ? 1 : pieces > 9 ? 0.45 : 0.2)
    case .tree where pieces > 8, .compactTree where pieces > 8:
      return SearchPlan(width: 4, trials: pieces > 12 ? 3 : 7, prior: pieces > 13 ? 1 : 0.45)
    case .principal, .horizon, .tree, .compactTree, .deepTree, .trajectory:
      return SearchPlan(
        width: pieces > 13 ? 6 : pieces > 8 ? 8 : 16,
        trials: pieces > 13 ? 2 : pieces > 9 ? 3 : 6,
        prior: pieces > 13 ? 1 : pieces > 9 ? 0.45 : 0.10)
    case .finish:
      return SearchPlan(
        width: pieces > 13 ? 6 : pieces > 10 ? 10 : 16,
        trials: pieces > 13 ? 2 : pieces > 10 ? 4 : 8,
        prior: pieces > 13 ? 0.65 : pieces > 9 ? 0.25 : 0.05)
    }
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
    let refine = (tier == .principal || tier == .horizon) && remaining > 8
    let extended = refine || ((tier == .anticipate || tier == .followup) && remaining > 8)
    let larger = tier == .deepTree && remaining > 6
    let proposals = min(candidates.count, larger ? 24 : tier == .breadth ? 32 : extended ? 12 : 16)
    let tree =
      larger || ((tier == .tree || tier == .compactTree) && remaining > 8)
      ? PolicyTree(search: self, width: proposals, tier: tier) : nil
    let lines = tier == .trajectory && remaining > 8 ? PolicyLines(search: self) : nil
    if let reports {
      let games = plan.playoutCount(startingWith: width)
      let work = lines != nil ? 31 : extended ? (tier == .anticipate ? 14 : 13) : 2
      let extra = refine ? min(8, proposals) * (tier == .principal ? 20 : 48) : 0
      reports.budget(2 + (remaining > 19 ? 0 : (tree?.work ?? (proposals * work + extra)) + games))
      reports.rank(
        candidates.prefix(3).map { Choice(placement: $0.placement, priority: Double($0.prior)) },
        work: 1)
    }
    do {
      let priors = try await ordered(candidates, seed: seed)
      selected = priors[0].placement.move
      reports?.rank(priors, work: 1)
      if remaining > 19 { return selected }
      let shortlist = Array(priors.prefix(proposals))
      var ranked: [Choice]
      if let lines {
        ranked = try await lines.select(from: shortlist, seed: seed, best: &selected)
      } else if let tree {
        ranked = try await tree.select(from: shortlist, best: &selected)
      } else if extended {
        ranked = try await scenarios(
          shortlist, seed: seed, anticipate: tier == .anticipate, best: &selected)
      } else {
        let estimates = try await values(of: shortlist, seed: seed)
        let weight = level.valueWeight(remaining: remaining)
        ranked = zip(shortlist, estimates).map { candidate, margin in
          Choice(placement: candidate.placement, priority: candidate.priority + weight * margin)
        }.sorted { $0.priority > $1.priority }
        selected = ranked[0].placement.move
        reports?.rank(ranked)
      }
      if refine {
        ranked = try await self.refine(
          ranked, from: shortlist, tier: tier, seed: seed, best: &selected)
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
