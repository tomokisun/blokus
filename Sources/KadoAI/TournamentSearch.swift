import KadoRules

struct SearchPlan {
  let width: Int
  let trials: Int
  let temperature: Double
  let prior: Double

  func candidates(for legalMoves: Int) -> Int {
    switch legalMoves {
    case 641...: min(width, 2)
    case 401...: min(width, 8)
    default: width
    }
  }

  init(level: Int, pieces: Int) {
    temperature =
      switch level {
      case 21: 0.90
      case 22: 0.48
      default: 0.11
      }
    prior = pieces > 13 ? 1.0 : pieces > 9 ? 0.55 : 0.25
    (width, trials) =
      switch level {
      case 21: pieces > 10 ? (1, 0) : (3, 1)
      case 22: pieces > 12 ? (1, 0) : (4, 1)
      case 23: pieces > 14 ? (1, 0) : pieces > 10 ? (5, 1) : (8, 1)
      default:
        switch pieces {
        case 18...: (1, 0)
        case 15...: (6, 1)
        case 12...: (9, 1)
        case 10...: (12, 2)
        default: (16, 3)
        }
      }
  }
}

private struct Candidate {
  let choice: Choice
  var total = 0.0
  var estimate = 0.0
}

struct TournamentSearch {
  let position: Position
  let player: Player
  let plan: SearchPlan
  let limit: SearchLimit

  func select(seed: UInt64) throws -> Move {
    let placements = position.placements()
    var selected = placements[0]
    guard placements.count > 1 else { return selected.move }
    if Player.allCases.allSatisfy({ $0 == player || position[$0].isOut }) {
      var solver = SoloSearch(player: player, limit: limit)
      return try solver.select(in: position, placements: placements)
    }
    do {
      var contenders = try ordered(placements, seed: seed)
      selected = contenders[0].choice.placement
      var playout = Playout(player: player, limit: limit)
      var random = RandomStream(seed: seed)
      var trials = plan.trials
      var visits = 0
      while contenders.count > 1 {
        for _ in 0..<trials {
          let sample = random.next()
          for index in contenders.indices {
            try limit.check()
            contenders[index].total += try playout.value(
              after: contenders[index].choice.placement, in: position, seed: sample,
              principal: visits == 0)
          }
          visits += 1
        }
        for index in contenders.indices {
          contenders[index].estimate =
            contenders[index].total / Double(visits)
            + plan.prior * contenders[index].choice.priority
        }
        contenders.sort { $0.estimate > $1.estimate }
        selected = contenders[0].choice.placement
        contenders.removeLast(contenders.count / 2)
        trials *= 2
      }
    } catch is SearchLimit.Expired {
      return selected.move
    }
    return selected.move
  }

  private func ordered(_ placements: [Placement], seed: UInt64) throws -> [Candidate] {
    let territory = Territory(position, for: player)
    var random = RandomStream(seed: seed)
    let width = plan.candidates(for: placements.count)
    var best = [Candidate]()
    best.reserveCapacity(width + 1)
    for (index, placement) in placements.enumerated() {
      if index.isMultiple(of: 64) { try limit.check() }
      let priority = territory.value(of: placement) + plan.temperature * random.gumbel()
      if best.count == width, priority <= best[width - 1].choice.priority { continue }
      let offset = best.firstIndex { priority > $0.choice.priority } ?? best.count
      let choice = Choice(placement: placement, priority: priority)
      best.insert(Candidate(choice: choice), at: offset)
      if best.count > width { best.removeLast() }
    }
    return best
  }
}
