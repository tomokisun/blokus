import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules

struct NeuralResults {
  let games: [PlayedTable]

  func report(mode: NeuralExperiment.Mode, entrants: [Entrant]) throws {
    var field = [Entrant]()
    for game in games {
      for seat in game.seats where !field.contains(seat) { field.append(seat) }
    }
    for player in field {
      var scores = [Int]()
      var first = 0
      var turns = 0
      var late = 0
      for game in games {
        for seat in Player.allCases where game.seats[seat.rawValue] == player {
          scores.append(game.scores[seat])
          if game.scores.place(of: seat) == .first { first += 1 }
          turns += game.moves[seat.rawValue]
          late += game.nearDeadline[seat.rawValue]
        }
      }
      let mean = Double(scores.reduce(0, +)) / Double(scores.count)
      print(
        player.name, "seats", scores.count, "first", first, "mean score", mean,
        "moves", turns, "at or past cutoff", late)
    }
    for player in entrants {
      for rival in field where player != rival {
        let result = NeuralComparison(games, player: player, against: rival)
        if result.count == 0 { continue }
        print(
          player.name, "vs", rival.name, "W/D/L", result.wins, result.draws, result.losses,
          "rate", result.rate, "Elo gap", result.gap, "game SE", result.error)
      }
    }
    if mode == .rate {
      let fit = try ratings(entrants: entrants)
      print("anchors", fit.rounded.prefix(24))
      for (offset, player) in entrants.enumerated() {
        let reordered = [player] + entrants.filter { $0 != player }
        let comparison = try ratings(entrants: reordered)
        let rating = fit.rounded[24 + offset]
        print(
          player.name, "Elo", rating, "gap vs 24", rating - fit.rounded[23],
          "game SE", comparison.gapErrors[23])
      }
    }
  }

  func ratings(entrants: [Entrant]) throws -> RatingFit {
    let anchors = Level.allCases.prefix(24).map(\.elo)
    func index(of opponent: Entrant) -> Int {
      switch opponent {
      case .search(let level): level.rawValue - 1
      case .neural: anchors.count + entrants.firstIndex(of: opponent)!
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

struct NeuralComparison {
  private(set) var wins = 0
  private(set) var draws = 0
  private(set) var losses = 0
  private var tables = [(points: Double, count: Double)]()

  init(_ games: [PlayedTable], player: Entrant, against rival: Entrant) {
    for game in games {
      var points = 0.0
      var total = 0.0
      for seat in Player.allCases where game.seats[seat.rawValue] == player {
        for other in Player.allCases where game.seats[other.rawValue] == rival {
          let outcome = game.scores.pairwisePoints(for: seat, against: other)
          points += outcome
          total += 1
          if outcome == 1 { wins += 1 } else if outcome == 0.5 { draws += 1 } else { losses += 1 }
        }
      }
      if total > 0 { tables.append((points, total)) }
    }
  }

  var count: Int { wins + draws + losses }
  var rate: Double { (Double(wins) + Double(draws) / 2) / Double(count) }
  var gap: Double { 400 * log10(rate / (1 - rate)) }
  var error: Double {
    let p = rate
    let variance = tables.reduce(0.0) { sum, game in
      let residual = game.points - p * game.count
      return sum + residual * residual
    }
    return 400 / log(10) * sqrt(variance) / Double(count) / (p * (1 - p))
  }
}
