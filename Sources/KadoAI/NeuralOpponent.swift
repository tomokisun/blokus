import KadoRules

package enum NeuralLevel: String, CaseIterable, Codable, Sendable {
  case forecast
  case immediate8
  case immediate16
  case reply8
  case reply16
  case capture
  case defend

  func proposals(remaining: Int) -> Int {
    switch self {
    case .immediate16, .reply16, .capture, .defend: remaining > 10 ? 16 : 8
    default: 8
    }
  }

  func valueWeight(remaining: Int) -> Double {
    switch self {
    case .forecast: 1.2
    case .immediate8: remaining > 13 ? 2.4 : remaining > 9 ? 1.6 : 0.65
    case .immediate16: remaining > 13 ? 3.2 : remaining > 9 ? 2.0 : 0.85
    case .reply8, .reply16, .capture, .defend: remaining > 13 ? 4.8 : remaining > 9 ? 3.2 : 1.3
    }
  }
}

enum NeuralProfile: Equatable, Sendable {
  case preset(NeuralLevel)
  case tree(DeepLevel, weights: PolicyWeights = .original)
  case placement(DeepPlacementSearch.Profile)
}

package struct NeuralOpponent: Sendable {
  private let profile: NeuralProfile
  private let evaluator: any PositionEvaluator

  package init(level: NeuralLevel, evaluator: any PositionEvaluator) {
    self.init(level: .preset(level), evaluator: evaluator)
  }

  init(level: NeuralProfile, evaluator: any PositionEvaluator) {
    profile = level
    self.evaluator = evaluator
  }

  @concurrent
  package func chooseMove(in position: Position, seed: UInt64) async throws -> Move? {
    try await chooseMove(in: position, seed: seed, limit: .live)
  }

  func chooseMove(
    in position: Position, seed: UInt64, limit: SearchLimit, reports: ThinkingReports? = nil
  ) async throws -> Move? {
    try Task.checkCancellation()
    guard let player = position.turn else { return nil }
    let move: Move
    switch profile {
    case .placement(let plan):
      guard let network = plan.network(from: evaluator) else { throw Opponent.ModelUnavailable() }
      let result = try await DeepPlacementSearch(network: network, profile: plan).select(
        in: position, seed: seed, reports: reports)
      try Task.checkCancellation()
      #if DEBUG
        Opponent.traceNeural?(.searchCompleted(visits: result.work, capped: result.capped))
      #endif
      if result.capped && Opponent.offlineSkillCalibration { throw SearchLimit.Expired() }
      return result.move
    case .tree(let tier, let weights):
      guard let selected = evaluator.evaluator(for: weights) else {
        throw Opponent.ModelUnavailable()
      }
      return try await tier.select(
        in: position, seed: seed, evaluator: selected, limit: .long, reports: reports)
    case .preset(let level):
      let search = NeuralSearch(
        level: level, evaluator: evaluator, position: position, player: player, limit: limit,
        reports: reports)
      move = try await search.select(seed: seed)
    }
    try Task.checkCancellation()
    return move
  }
}

struct NeuralSearch {
  let level: NeuralLevel
  let evaluator: any PositionEvaluator
  let position: Position
  let player: Player
  let limit: SearchLimit
  let reports: ThinkingReports?

  var remaining: Int { position[player].inventory.piecesLeft }

  private var inferenceStartLimit: SearchLimit {
    SearchLimit(deadline: limit.deadline?.advanced(by: .milliseconds(-110)))
  }

  private var rolloutLimit: SearchLimit {
    SearchLimit(deadline: limit.deadline?.advanced(by: .milliseconds(-95)))
  }

  func select(seed: UInt64) async throws -> Move {
    let candidates = PolicyCandidate.ranked(in: position, for: player)
    var selected = candidates[0].placement.move
    guard candidates.count > 1 else { return selected }
    if Player.allCases.allSatisfy({ $0 == player || position[$0].isOut }) {
      var solver = SoloSearch(player: player, limit: rolloutLimit)
      return try solver.select(
        in: position, placements: candidates.map(\.placement), reports: reports)
    }
    do {
      let plan =
        level == .forecast
        ? SearchPlan(level: 24, pieces: remaining) : SearchPlan(compactRaceWith: remaining)
      let width = plan.candidates(for: candidates.count)
      let proposals = level.proposals(remaining: remaining)
      let ceiling = candidates.count > 640 ? 4 : max(width, proposals)
      if let reports {
        let active = min(candidates.count, ceiling)
        let rounds = level == .immediate8 || level == .immediate16 ? 1 : 2
        let games = level == .forecast ? 0 : plan.playoutCount(startingWith: min(width, active))
        reports.budget(2 + (remaining > 19 ? 0 : active * rounds + games))
        reports.rank(
          candidates.prefix(3).map { Choice(placement: $0.placement, priority: Double($0.prior)) },
          work: 1)
      }
      let priors = try await ordered(candidates, seed: seed)
      reports?.rank(priors, work: 1)
      selected = priors[0].placement.move
      if remaining > 19 { return selected }
      let shortlist = Array(priors.prefix(ceiling))
      let estimates = try await values(of: shortlist, seed: seed)
      let weight = level.valueWeight(remaining: remaining)
      let ranked = zip(shortlist, estimates).map { candidate, margin in
        Choice(placement: candidate.placement, priority: candidate.priority + weight * margin)
      }.sorted { $0.priority > $1.priority }
      selected = ranked[0].placement.move
      reports?.rank(ranked)
      if level == .forecast || width == 1 { return selected }
      let tournament = TournamentSearch(
        position: position, player: player, plan: plan, limit: rolloutLimit, reports: reports)
      return try tournament.select(from: Array(ranked.prefix(width)), seed: seed)
    } catch is SearchLimit.Expired where !Opponent.offlineSkillCalibration {
      return selected
    }
  }

  func ordered(_ candidates: [PolicyCandidate], seed: UInt64, tier: DeepLevel? = nil) async throws
    -> [Choice]
  {
    try limit.check()
    let input = PositionFeatures(position, perspective: BoardPerspective(player))
    let prediction = try await infer([input])
    let root = prediction[0]
    let encoding = PolicyEncoding(position, for: player)
    var random = RandomStream(seed: seed)
    let ply = Player.allCases.reduce(84) { $0 - position[$1].inventory.piecesLeft }
    let scale = tier?.priorScale(ply: ply) ?? Self.priorScale(ply: ply)
    return candidates.prefix(PolicyEncoding.candidates).map { candidate in
      let adjustment = root.priorityAdjustment(
        for: candidate.placement, encoding: encoding, level: level, scale: scale,
        fullPolicy: tier?.usesTeacherPrior == true)
      let value = Double(candidate.prior) + adjustment + 0.11 * random.gumbel()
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

  func values(of candidates: [Choice], seed: UInt64) async throws -> [Double] {
    var positions = candidates.map { choice in
      var child = position
      child.playGenerated(choice.placement)
      return child
    }
    var immediate = [Double]()
    let size = evaluator.batchSize
    do {
      for start in stride(from: 0, to: positions.count, by: size) {
        let end = min(start + size, positions.count)
        immediate += try await margins(Array(positions[start..<end]))
      }
      if level == .immediate8 || level == .immediate16 { return immediate }
      for index in positions.indices {
        var random = RandomStream(seed: seed)
        while let mover = positions[index].turn, mover != player, !positions[index][player].isOut {
          try inferenceStartLimit.check()
          try reply(in: &positions[index], mover: mover, random: &random)
        }
      }
      let continuation = try await margins(positions)
      let first = level == .forecast ? 0.35 : 0.55
      return zip(immediate, continuation).map { first * $0 + (1 - first) * $1 }
    } catch is SearchLimit.Expired where !Opponent.offlineSkillCalibration {
      guard !immediate.isEmpty else { throw SearchLimit.Expired() }
      return immediate
    }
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

  func infer(_ features: [PositionFeatures]) async throws -> [PositionEstimate] {
    try inferenceStartLimit.check()
    let predictions: [PositionEstimate]
    if let cutoff = rolloutLimit.deadline {
      predictions = try await withThrowingTaskGroup(of: [PositionEstimate].self) { tasks in
        tasks.addTask {
          try inferenceStartLimit.check()
          return try await evaluator.evaluate(features)
        }
        tasks.addTask {
          try await Task.sleep(until: cutoff, clock: .continuous)
          throw SearchLimit.Expired()
        }
        defer { tasks.cancelAll() }
        return try await tasks.next()!
      }
    } else {
      predictions = try await evaluator.evaluate(features)
    }
    try limit.check()
    guard predictions.count == features.count else { throw NeuralEvaluationError.wrongBatchSize }
    #if DEBUG
      Opponent.traceNeural?(.positionsEvaluated(predictions.count))
    #endif
    return predictions
  }

  private func margins(_ nodes: [Position]) async throws -> [Double] {
    var values = [Double](repeating: 0, count: nodes.count)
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
        reports?.advance(1)
      }
    }
    let size = evaluator.batchSize
    for start in stride(from: 0, to: inputs.count, by: size) {
      let end = min(start + size, inputs.count)
      let estimates = try await infer(Array(inputs[start..<end]))
      reports?.advance(estimates.count)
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
