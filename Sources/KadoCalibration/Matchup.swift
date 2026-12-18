import Foundation
import KadoAI
import KadoRules

struct Matchup {
  private(set) var wins = 0
  private(set) var draws = 0
  private(set) var losses = 0
  private(set) var margin = 0
  private var tables = [(points: Double, count: Double)]()

  init(_ stronger: Level, against weaker: Level, matches: [Match], scores: [Scores]) {
    for (match, final) in zip(matches, scores) {
      record(final, player: stronger, rival: weaker) { match.levels[$0] }
    }
  }

  init(_ games: [PlayedTable], player: Entrant, against rival: Entrant) {
    for game in games {
      record(game.scores, player: player, rival: rival) { game.seats[$0.rawValue] }
    }
  }

  private mutating func record<Agent: Equatable>(
    _ final: Scores, player: Agent, rival: Agent, at: (Player) -> Agent
  ) {
    let before = count
    let previous = points
    for seat in Player.allCases where at(seat) == player {
      for other in Player.allCases where at(other) == rival {
        let difference = final[seat] - final[other]
        margin += difference
        if difference > 0 {
          wins += 1
        } else if difference == 0 {
          draws += 1
        } else {
          losses += 1
        }
      }
    }
    if count > before { tables.append((points - previous, Double(count - before))) }
  }

  var count: Int { wins + draws + losses }
  var points: Double { Double(wins) + Double(draws) / 2 }
  var rate: Double { points / Double(count) }
  var meanMargin: Double { Double(margin) / Double(count) }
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
