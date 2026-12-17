import KadoRules

extension MoveAnalyser {
  public static let reference = MoveAnalyser(identifier: "territory-playout-v1") { decision in
    try SearchEvaluation.evaluate(decision, playToEnd: true)
  }

  public static let territory = MoveAnalyser(identifier: "territory-v1") { decision in
    try SearchEvaluation.evaluate(decision, playToEnd: false)
  }
}

private enum SearchEvaluation {
  static func evaluate(_ decision: MoveDecision, playToEnd: Bool) throws -> MoveEvaluation {
    let territory = Territory(decision.position, for: decision.player)
    var values = [Double]()
    values.reserveCapacity(decision.placements.count)
    for (index, placement) in decision.placements.enumerated() {
      if index.isMultiple(of: 64) { try decision.checkCancellation() }
      values.append(territory.value(of: placement))
    }
    guard playToEnd, values.count > 3 else { return MoveEvaluation(values: values) }
    let pieces = decision.position[decision.player].inventory.piecesLeft
    let plan = SearchPlan(level: Level.strongest.rawValue, pieces: pieces)
    let width = plan.candidates(for: values.count)
    let shortlist = values.indices.sorted { values[$0] > values[$1] }.prefix(width)
    guard width > 1, shortlist.contains(decision.chosenIndex) else {
      return MoveEvaluation(values: values, forecastOrder: Array(shortlist))
    }
    let limit = SearchLimit(deadline: decision.deadline)
    var playout = Playout(player: decision.player, limit: limit)
    var ranked = [(index: Int, score: Double)]()
    do {
      for index in shortlist {
        try limit.check()
        let outcome = try playout.value(
          after: decision.placements[index], in: decision.position, seed: 0, principal: true)
        ranked.append((index, outcome + plan.prior * values[index]))
      }
    } catch is SearchLimit.Expired {
      throw MoveAnalysis.AnalysisError.deadlineExceeded
    }
    let order = ranked.sorted { $0.score > $1.score }.map(\.index)
    return MoveEvaluation(values: values, forecastOrder: order)
  }
}
