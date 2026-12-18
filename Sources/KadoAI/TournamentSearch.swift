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

  func playoutCount(startingWith width: Int) -> Int {
    var active = width
    var samples = trials
    var total = 0
    while active > 1 {
      total += active * samples
      samples *= 2
      active -= active / 2
    }
    return total
  }

  init(width: Int, trials: Int, prior: Double) {
    self.width = width
    self.trials = trials
    self.prior = prior
    temperature = 0.11
  }

  init(compactRaceWith pieces: Int) {
    temperature = 0.11
    prior = pieces > 13 ? 1.0 : pieces > 9 ? 0.65 : 0.25
    width = pieces > 17 ? 1 : pieces > 11 ? 4 : 8
    trials = pieces > 9 ? 1 : 2
  }

  init(level: Int, pieces: Int) {
    temperature =
      switch level {
      case 21: 0.90
      case 22: 0.67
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

  private let reports: ThinkingReports?

  init(
    position: Position, player: Player, plan: SearchPlan, limit: SearchLimit,
    reports: ThinkingReports? = nil
  ) {
    self.position = position
    self.player = player
    self.plan = plan
    self.limit = limit
    self.reports = reports
  }

  func select(seed: UInt64) throws -> Move {
    let placements = position.placements()
    guard placements.count > 1 else { return placements[0].move }
    if Player.allCases.allSatisfy({ $0 == player || position[$0].isOut }) {
      var solver = SoloSearch(player: player, limit: limit)
      return try solver.select(in: position, placements: placements, reports: reports)
    }
    do {
      let choices = try ordered(placements, seed: seed)
      return try select(from: choices, seed: seed)
    } catch is SearchLimit.Expired {
      return placements[0].move
    }
  }

  func select(from choices: [Choice], seed: UInt64) throws -> Move {
    var contenders = choices.map { Candidate(choice: $0) }
    var selected = choices[0].placement
    do {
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
          reports?.advance(contenders.count)
        }
        for index in contenders.indices {
          contenders[index].estimate =
            contenders[index].total / Double(visits)
            + plan.prior * contenders[index].choice.priority
        }
        contenders.sort { $0.estimate > $1.estimate }
        selected = contenders[0].choice.placement
        reports?.rank(
          contenders.prefix(3).map { Choice(placement: $0.choice.placement, priority: $0.estimate) }
        )
        contenders.removeLast(contenders.count / 2)
        trials *= 2
      }
    } catch is SearchLimit.Expired {
      return selected.move
    }
    return selected.move
  }

  private func ordered(_ placements: [Placement], seed: UInt64) throws
    -> [Choice]
  {
    let territory = Territory(position, for: player)
    var random = RandomStream(seed: seed)
    let width = plan.candidates(for: placements.count)
    let keep = reports == nil ? width : max(3, width)
    var best = [Choice]()
    best.reserveCapacity(keep + 1)
    for (index, placement) in placements.enumerated() {
      if index.isMultiple(of: 64) { try limit.check() }
      let priority = territory.value(of: placement) + plan.temperature * random.gumbel()
      if best.count == keep, priority <= best[keep - 1].priority { continue }
      let offset = best.firstIndex { priority > $0.priority } ?? best.count
      let choice = Choice(placement: placement, priority: priority)
      best.insert(choice, at: offset)
      if best.count > keep { best.removeLast() }
    }
    if let reports {
      let actual = min(width, best.count)
      reports.budget(1 + plan.playoutCount(startingWith: actual))
      reports.rank(best, work: 1)
      if best.count > actual { best.removeLast(best.count - actual) }
    }
    return best
  }
}
