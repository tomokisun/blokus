import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct NeuralResults {
  let games: [PlayedTable]

  func report(mode: NeuralExperiment.Mode, entrants: [Entrant]) throws {
    if mode == .seats {
      var placements = Placements()
      for game in games { placements.record(game.scores) }
      print("seats", entrants.map(\.name), "games", games.count, placements.percentages)
    }
    var field = [Entrant]()
    for game in games {
      for seat in game.seats where !field.contains(seat) { field.append(seat) }
    }
    for player in field {
      var scores = [Int]()
      var first = 0
      var times = [Double]()
      var turns = 0
      var late = 0
      for game in games {
        for seat in Player.allCases where game.seats[seat.rawValue] == player {
          scores.append(game.scores[seat])
          if game.scores.place(of: seat) == .first { first += 1 }
          times += game.milliseconds[seat.rawValue]
          turns += game.moves[seat.rawValue]
          late += game.nearDeadline[seat.rawValue]
        }
      }
      let mean = Double(scores.reduce(0, +)) / Double(scores.count)
      print(
        player.name, "seats", scores.count, "first", first, "mean score", mean,
        "moves", turns, "at or past cutoff", late)
      if !times.isEmpty {
        times.sort()
        print(
          player.name, "median/p95/max ms", times[times.count / 2],
          times[(times.count * 95 - 1) / 100], times.last!)
      }
    }
    for player in field where entrants.contains(player) {
      for rival in field where player != rival {
        let result = Matchup(games, player: player, against: rival)
        if result.count == 0 { continue }
        print(
          player.name, "vs", rival.name, "W/D/L", result.wins, result.draws, result.losses,
          "rate", result.rate, "Elo gap", result.gap, "game SE", result.error,
          "95% CI", result.gap - 1.96 * result.error, result.gap + 1.96 * result.error)
      }
    }
    if mode == .gate {
      let subset = games.filter { $0.seats.count { $0 == entrants[1] } == 3 }
      let direct = Matchup(subset, player: entrants[0], against: entrants[1])
      print(
        "three champions", subset.count, "W/D/L", direct.wins, direct.draws, direct.losses,
        "gap", direct.gap, "95% CI", direct.gap - 1.96 * direct.error,
        direct.gap + 1.96 * direct.error)
    }
    let candidates = field.filter(\.isExperiment)
    guard mode == .rate || mode == .compare || mode == .gate, !candidates.isEmpty,
      candidates.count < field.count
    else { return }
    let fixed = field.compactMap { entrant -> Int? in
      guard case .search(let level) = entrant else { return nil }
      return level.rawValue
    }.max()!
    print("anchors", Level.allCases.prefix(fixed).map(\.elo))
    for player in candidates {
      let reordered = [player] + candidates.filter { $0 != player }
      let fit = try ratings(entrants: reordered, fixed: fixed)
      let rating = fit.ratings[fixed]
      let gap = rating - fit.ratings[fixed - 1]
      let error = fit.gapErrors[fixed - 1]
      print(
        player.name, "Elo", rating, "gap vs", fixed, gap, "game SE", error, "95% CI",
        gap - 1.96 * error, gap + 1.96 * error)
    }
  }

  func ratings(entrants: [Entrant], fixed: Int = 24) throws -> RatingFit {
    let anchors = Level.allCases.prefix(fixed).map(\.elo)
    func index(of opponent: Entrant) -> Int {
      switch opponent {
      case .search(let level): level.rawValue - 1
      case .neural, .deep, .baseline: anchors.count + entrants.firstIndex(of: opponent)!
      }
    }
    let pairs = games.map { game in
      var comparisons = [Comparison]()
      for a in Player.allCases {
        for b in Player.allCases where b.rawValue > a.rawValue {
          let i = index(of: game.seats[a.rawValue])
          let j = index(of: game.seats[b.rawValue])
          if i == j { continue }
          comparisons.append(
            Comparison(first: i, second: j, result: game.scores.pairwisePoints(for: a, against: b)))
        }
      }
      return comparisons
    }
    return try BradleyTerry.fit(pairs, count: anchors.count + entrants.count, anchors: anchors)
  }
}
