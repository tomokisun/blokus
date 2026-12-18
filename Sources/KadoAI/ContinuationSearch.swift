import KadoRules

extension NeuralSearch {
  func refine(
    _ ranked: [Choice], from priors: [Choice], tier: DeepLevel, seed: UInt64, best: inout Move
  ) async throws -> [Choice] {
    let candidates = Array(ranked.prefix(8))
    let weight = level.valueWeight(remaining: remaining)
    let starting = candidates.map { choice in
      priors.first { $0.placement.move == choice.placement.move }!.priority
    }
    let roots = candidates.map { candidate in
      var state = position
      state.playGenerated(candidate.placement)
      return state
    }
    let samples = tier == .principal ? 1 : 3
    var sums = [Double](repeating: 0, count: roots.count)
    var stream = RandomStream(seed: seed ^ 0xE67F_4B38)
    var leaders = candidates
    for sample in 0..<samples {
      let baseSeed = stream.next()
      var nodes = roots
      for index in nodes.indices {
        var random = RandomStream(seed: baseSeed)
        while let mover = nodes[index].turn, mover != player, !nodes[index][player].isOut {
          try limit.check()
          if tier == .principal {
            let response = try await bestReply(
              in: nodes[index], player: mover, seed: random.next(),
              temperature: 0)
            nodes[index].playGenerated(response)
          } else {
            try reply(
              in: &nodes[index], mover: mover, random: &random, temperature: [0.15, 0.5, 1][sample])
          }
        }
      }
      let estimates = try await continuation(
        from: nodes, seed: stream.next(), width: tier == .principal ? 8 : 4,
        depth: tier == .principal ? 1 : 2
      )
      let fraction = 0.55 * Double(sample + 1) / Double(samples)
      leaders = candidates.indices.map { index in
        sums[index] += estimates[index]
        let projection = starting[index] + weight * sums[index] / Double(sample + 1)
        let value = candidates[index].priority * (1 - fraction) + projection * fraction
        return Choice(placement: candidates[index].placement, priority: value)
      }.sorted { $0.priority > $1.priority }
      best = leaders[0].placement.move
      reports?.rank(leaders)
    }
    return leaders
  }

  private func continuation(from nodes: [Position], seed: UInt64, width: Int, depth: Int)
    async throws -> [Double]
  {
    var children = [Position]()
    var ranges = [Range<Int>]()
    for node in nodes {
      try limit.check()
      let start = children.count
      if node.turn == player {
        for candidate in PolicyCandidate.ranked(in: node, for: player).prefix(width) {
          var child = node
          child.playGenerated(candidate.placement)
          children.append(child)
        }
      } else {
        children.append(node)
      }
      ranges.append(start..<children.count)
    }
    var projections = try await margins(children)
    if depth > 1 {
      for index in children.indices {
        var random = RandomStream(seed: seed)
        while let mover = children[index].turn, mover != player, !children[index][player].isOut {
          try reply(in: &children[index], mover: mover, random: &random, temperature: 0.4)
        }
      }
      let futures = try await continuation(from: children, seed: seed, width: 3, depth: depth - 1)
      for index in projections.indices {
        projections[index] += 0.65 * (futures[index] - projections[index])
      }
    }
    return ranges.map { projections[$0].max()! }
  }
}
