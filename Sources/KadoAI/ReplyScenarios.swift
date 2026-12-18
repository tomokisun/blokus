import KadoRules

extension NeuralSearch {
  func scenarios(
    _ choices: [Choice], seed: UInt64, anticipate: Bool, best: inout Move
  ) async throws -> [Choice] {
    let roots = choices.map { choice in
      var node = position
      node.playGenerated(choice.placement)
      return node
    }
    var scores = try await margins(roots)
    var ranked = candidates(choices, scores: scores)
    best = ranked[0].placement.move
    reports?.rank(ranked)
    var samples = 0.0
    var random = RandomStream(seed: seed)
    let lines = anticipate ? 1 : 3
    for trial in 0..<lines {
      let lineSeed = random.next()
      var replies = roots
      for index in replies.indices {
        var stream = RandomStream(seed: lineSeed)
        while let mover = replies[index].turn, mover != player, !replies[index][player].isOut {
          try limit.check()
          if anticipate {
            let move = try await bestReply(in: replies[index], player: mover, seed: stream.next())
            replies[index].playGenerated(move)
          } else {
            let temperature = trial == 0 ? 0.11 : trial == 1 ? 0.5 : 1.1
            try reply(in: &replies[index], mover: mover, random: &stream, temperature: temperature)
          }
        }
      }
      let next = try await margins(replies)
      let future = anticipate ? next : try await opportunities(replies, fallback: next)
      let phase = anticipate ? 0.6 : 0.7 / Double(lines)
      samples += phase
      for i in scores.indices {
        let estimate = 0.35 * next[i] + 0.65 * future[i]
        scores[i] += phase / (1 - (anticipate ? 0.6 : 0.7) + samples) * (estimate - scores[i])
      }
      ranked = candidates(choices, scores: scores)
      best = ranked[0].placement.move
      reports?.rank(ranked)
    }
    return ranked
  }

  private func candidates(_ choices: [Choice], scores: [Double]) -> [Choice] {
    let weight = level.valueWeight(remaining: remaining)
    return zip(choices, scores).map { choice, score in
      Choice(placement: choice.placement, priority: choice.priority + weight * score)
    }.sorted { $0.priority > $1.priority }
  }

  private func opportunities(_ replies: [Position], fallback: [Double]) async throws -> [Double] {
    var followups = [Position]()
    var branches = [Range<Int>]()
    for node in replies {
      try limit.check()
      let start = followups.count
      if node.turn == player {
        for candidate in PolicyCandidate.ranked(in: node, for: player).prefix(3) {
          var child = node
          child.playGenerated(candidate.placement)
          followups.append(child)
        }
      }
      branches.append(start..<followups.count)
    }
    let estimates = try await margins(followups)
    return zip(branches, fallback).map { estimates[$0].max() ?? $1 }
  }

  func bestReply(in node: Position, player mover: Player, seed: UInt64, temperature: Double = 0.22)
    async throws
    -> Placement
  {
    let options = PolicyCandidate.ranked(in: node, for: mover).prefix(4)
    guard options.count > 1 else { return options[0].placement }
    let children = options.map { candidate in
      var child = node
      child.playGenerated(candidate.placement)
      return child
    }
    let opponent = NeuralSearch(
      level: level, evaluator: evaluator, position: node, player: mover, limit: limit,
      reports: reports)
    let estimates = try await opponent.margins(children)
    let weight = level.valueWeight(remaining: opponent.remaining)
    var random = RandomStream(seed: seed)
    return zip(options, estimates).map { candidate, score in
      Choice(
        placement: candidate.placement,
        priority: Double(candidate.prior) + weight * score + temperature * random.gumbel())
    }.max { $0.priority < $1.priority }!.placement
  }
}
