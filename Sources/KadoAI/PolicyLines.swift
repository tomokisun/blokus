import KadoRules

struct PolicyLines {
  let search: NeuralSearch
  private var player: Player { search.player }

  private struct State {
    let position: Position
    let prediction: PositionEstimate?
    let margin: Double

    func choices(noise: Double, seed: UInt64) -> [Choice] {
      guard let mover = position.turn, let prediction else { return [] }
      let encoder = PolicyEncoding(position, for: mover)
      let ply = 84 - Player.allCases.reduce(0) { $0 + position[$1].inventory.piecesLeft }
      let scale = Self.priorScale(ply)
      var random = RandomStream(seed: seed)
      return PolicyCandidate.ranked(in: position, for: mover).prefix(32).map { option in
        let indices = encoder.indices(for: option.placement)
        let policy = prediction.priorityAdjustment(for: indices, level: .forecast, scale: 1)
        let value = scale * Double(option.prior) + policy + noise * random.gumbel()
        return Choice(placement: option.placement, priority: value)
      }.sorted { $0.priority > $1.priority }
    }

    private static func priorScale(_ ply: Int) -> Double {
      switch ply {
      case ..<8: 9
      case ..<16: 1.45
      case ..<40: 0.75
      case ..<48: 0.87
      case ..<56: 0.69
      case ..<64: 0.81
      default: 1.47
      }
    }
  }

  func select(from choices: [Choice], seed: UInt64, best: inout Move) async throws -> [Choice] {
    let roots = try await evaluate(
      choices.map { candidate in
        var position = search.position
        position.playGenerated(candidate.placement)
        return position
      })
    var stream = RandomStream(seed: seed)
    var scores = roots.map(\.margin)
    var ranked = rank(choices, scores: scores)
    best = ranked[0].placement.move
    search.reports?.rank(ranked)
    for (trial, noise) in [0.0, 0.7, 1.1].enumerated() {
      let replies = try await opponents(from: roots, noise: noise, seed: stream.next())
      let following = try await strongestReplies(from: replies, seed: stream.next())
      let end = try await opponents(from: following, noise: noise, seed: stream.next())
      for index in scores.indices {
        let value =
          0.3 * replies[index].margin + 0.3 * following[index].margin + 0.4 * end[index].margin
        scores[index] += (value - scores[index]) / Double(trial + 2)
      }
      ranked = rank(choices, scores: scores)
      best = ranked[0].placement.move
      search.reports?.rank(ranked)
    }
    return ranked
  }

  private func rank(_ choices: [Choice], scores: [Double]) -> [Choice] {
    let weight = search.level.valueWeight(remaining: search.remaining)
    return zip(choices, scores).map {
      Choice(placement: $0.placement, priority: $0.priority + weight * $1)
    }.sorted { $0.priority > $1.priority }
  }

  private func opponents(from start: [State], noise: Double, seed: UInt64) async throws -> [State] {
    var states = start
    var stream = RandomStream(seed: seed)
    for _ in 0..<3 {
      let draw = stream.next()
      var slots = [Int]()
      var nodes = [Position]()
      for index in states.indices {
        try search.limit.check()
        var position = states[index].position
        guard let mover = position.turn, mover != player, !position[player].isOut else { continue }
        let chosen = states[index].choices(noise: noise, seed: draw)[0]
        position.playGenerated(chosen.placement)
        slots.append(index)
        nodes.append(position)
      }
      if slots.isEmpty { break }
      let updated = try await evaluate(nodes)
      for (index, state) in zip(slots, updated) { states[index] = state }
    }
    return states
  }

  private func strongestReplies(from states: [State], seed: UInt64) async throws -> [State] {
    var options = [Position]()
    var branches = [Range<Int>]()
    for state in states {
      try search.limit.check()
      let start = options.count
      if state.position.turn == player {
        for choice in state.choices(noise: 0.1, seed: seed).prefix(4) {
          var child = state.position
          child.playGenerated(choice.placement)
          options.append(child)
        }
      }
      branches.append(start..<options.count)
    }
    let evaluated = try await evaluate(options)
    return zip(branches, states).map { range, fallback in
      evaluated[range].max { $0.margin < $1.margin } ?? fallback
    }
  }

  private func evaluate(_ positions: [Position]) async throws -> [State] {
    var result = [State]()
    let size = search.evaluator.batchSize
    for start in stride(from: 0, to: positions.count, by: size) {
      try search.limit.check()
      let batch = positions[start..<min(start + size, positions.count)]
      let inputs = batch.compactMap { node in
        node.turn.map { PositionFeatures(node, perspective: BoardPerspective($0)) }
      }
      let outputs = inputs.isEmpty ? [] : try await search.infer(inputs)
      var iterator = outputs.makeIterator()
      for position in batch {
        if let mover = position.turn, let prediction = iterator.next() {
          result.append(
            State(
              position: position, prediction: prediction,
              margin: prediction.margin(for: player, relativeTo: mover)))
        } else if let scores = position.finalScores {
          let total = Player.allCases.reduce(0) { $0 + min(4, scores[$1]) }
          result.append(
            State(
              position: position, prediction: nil,
              margin: Double(min(4, scores[player])) - Double(total) / 4))
        }
      }
      search.reports?.advance(batch.count)
    }
    return result
  }
}
