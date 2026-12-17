import KadoAI
import KadoRules
import Testing

@testable import KadoCalibration

struct SkillGamesTests {
  @Test func everyRoundCoversTheEntireLadderAndRotatesEachQuartetThroughBlue() {
    let games = SkillGames.schedule(rounds: 1, seed: 7)
    #expect(Set(games.map(\.levels.blue)) == Set(Level.allCases))
    #expect(games.count.isMultiple(of: 4))
    for start in stride(from: 0, to: games.count, by: 4) {
      let quartet = games[start..<(start + 4)]
      for player in Player.allCases {
        #expect(quartet.map { $0.levels[player] }.sorted() == quartet.map(\.levels.blue).sorted())
      }
    }
    let repeated = SkillGames.schedule(rounds: 1, seed: 7)
    #expect(games.map(\.seed) == repeated.map(\.seed))
    #expect(games.map(\.levels) == repeated.map(\.levels))
  }
}
