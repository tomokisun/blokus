import KadoAI
import KadoRules

struct Matchup {
  private(set) var wins = 0
  private(set) var draws = 0
  private(set) var losses = 0
  private(set) var margin = 0

  init(_ stronger: Level, against weaker: Level, matches: [Match], scores: [Scores]) {
    for (match, final) in zip(matches, scores) {
      for seat in Player.allCases where match.levels[seat] == stronger {
        for other in Player.allCases where match.levels[other] == weaker {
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
    }
  }

  var count: Int { wins + draws + losses }
  var points: Double { Double(wins) + Double(draws) / 2 }
  var rate: Double { points / Double(count) }
  var meanMargin: Double { Double(margin) / Double(count) }
}
