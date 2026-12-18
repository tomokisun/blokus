import KadoRules

package struct SearchLimit {
  package static let moveBudget = Duration.milliseconds(185)
  package static let longMoveBudget = Duration.seconds(10)
  let deadline: ContinuousClock.Instant?

  private static let deliveryReserve = Duration.milliseconds(50)

  static var long: Self {
    #if DEBUG
      let reserve = Duration.milliseconds(200)
    #else
      let reserve = deliveryReserve
    #endif
    return Self(deadline: .now + longMoveBudget - reserve)
  }

  static var live: Self {
    #if DEBUG
      Self(deadline: .now + longMoveBudget - deliveryReserve)
    #else
      Self(deadline: .now + moveBudget)
    #endif
  }

  struct Expired: Error {}

  func check() throws {
    try Task.checkCancellation()
    if let deadline, ContinuousClock.now >= deadline { throw Expired() }
  }
}

private func placementKey(_ placement: Placement, for player: Player) -> UInt64 {
  let code = UInt64(placement.catalogueIndex) | (UInt64(player.rawValue) << 17)
  var key = RandomStream(seed: code)
  return key.next()
}

private struct Replies {
  let position: Position
  let choices: [Choice]
}

struct Playout {
  let player: Player
  let limit: SearchLimit
  private var cache: [UInt64: Replies] = [:]
  private var cachedChoices = 0

  init(player: Player, limit: SearchLimit) {
    self.player = player
    self.limit = limit
  }

  func principalValue(after placement: Placement, in root: Position) throws -> Double {
    var position = root
    position.playGenerated(placement)
    while let mover = position.turn {
      try limit.check()
      let replies = position.placements()
      var best = replies[0]
      if replies.count > 1 {
        let field = Territory(position, for: mover)
        var value = field.value(of: best)
        for index in replies.indices.dropFirst() {
          if index.isMultiple(of: 64) { try limit.check() }
          let score = field.value(of: replies[index])
          if score > value {
            value = score
            best = replies[index]
          }
        }
      }
      position.playGenerated(best)
    }
    return utility(position.finalScores!)
  }

  mutating func value(
    after placement: Placement, in root: Position, seed: UInt64, principal: Bool
  ) throws -> Double {
    var random = RandomStream(seed: seed)
    var position = root
    var key = placementKey(placement, for: player)
    position.playGenerated(placement)
    var depth = 1
    while let mover = position.turn {
      try limit.check()
      let temperature = principal ? 0.0 : mover == player ? 0.12 : 0.54
      let move = try reply(
        in: position, mover: mover, depth: depth, key: key, temperature: temperature,
        random: &random)
      key &+= placementKey(move, for: mover)
      position.playGenerated(move)
      depth += 1
    }
    return utility(position.finalScores!)
  }

  private mutating func reply(
    in position: Position, mover: Player, depth: Int, key: UInt64, temperature: Double,
    random: inout RandomStream
  ) throws -> Placement {
    var best: Placement?
    var priority = -Double.infinity
    if let cached = cache[key], cached.position == position {
      for choice in cached.choices {
        let value = choice.priority + (temperature == 0 ? 0 : temperature * random.gumbel())
        if value > priority {
          best = choice.placement
          priority = value
        }
      }
    } else {
      let moves = position.placements()
      if moves.count == 1 { return moves[0] }
      let store =
        (depth <= 5 || moves.count <= 16) && cache.count < 384
        && cachedChoices + moves.count <= 24_000
      var replies: [Choice] = []
      if store { replies.reserveCapacity(moves.count) }
      let territory = Territory(position, for: mover)
      for (index, placement) in moves.enumerated() {
        if index.isMultiple(of: 128) { try limit.check() }
        let score = territory.value(of: placement)
        if store { replies.append(Choice(placement: placement, priority: score)) }
        let value = score + (temperature == 0 ? 0 : temperature * random.gumbel())
        if value > priority {
          best = placement
          priority = value
        }
      }
      if store {
        cache[key] = Replies(position: position, choices: replies)
        cachedChoices += replies.count
      }
    }
    return best!
  }

  private func utility(_ scores: Scores) -> Double {
    var value = Double(min(3, scores[player]))
    for rival in Player.allCases where rival != player {
      value += 1.2 * scores.pairwisePoints(for: player, against: rival)
      value -= 0.18 * Double(min(3, scores[rival]))
    }
    return value
  }
}
