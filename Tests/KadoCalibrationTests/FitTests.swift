import KadoRules
import Testing

@testable import KadoCalibration

struct FitTests {
  @Test func tenToOneOddsSpanFourHundredEloAndTheFirstLevelIsFixed() throws {
    let wins = Array(repeating: [Comparison(first: 1, second: 0, result: 1)], count: 10)
    let fit = try BradleyTerry.fit(wins + [[Comparison(first: 0, second: 1, result: 1)]], count: 2)
    #expect(fit.rounded == [800, 1200])
    #expect(fit.gapErrors[0] > 0)
  }

  @Test func everyQuartetVisitsEverySeatExactlyOnce() {
    let games = SelfPlay.schedule(rounds: 1, seed: 42)
    for first in stride(from: 0, to: games.count, by: 4) {
      let quartet = games[first..<(first + 4)]
      let reference = quartet.map { $0.levels.blue }.sorted()
      for player in Player.allCases {
        let levels = quartet.map { $0.levels[player] }.sorted()
        if levels != reference {
          Issue.record("A quartet was not rotated through each seat")
          return
        }
      }
    }
    #expect(games.count.isMultiple(of: 4))
  }
}
