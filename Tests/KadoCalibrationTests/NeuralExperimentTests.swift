import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import KadoCalibration

struct NeuralExperimentTests {
  @Test func everyExperimentalLineupPlaysFourRotationsAgainstTheChampion() throws {
    let experiment = try NeuralExperiment(["rate", "3", "712"])
    let games = experiment.schedule()
    #expect(games.count == NeuralLevel.allCases.count * 12)
    for start in stride(from: 0, to: games.count, by: 4) {
      let group = games[start..<(start + 4)]
      let reference = games[start].seats.map(\.name).sorted()
      #expect(games[start].seats.contains(.champion))
      for player in Player.allCases {
        #expect(group.map { $0.seats[player.rawValue].name }.sorted() == reference)
      }
    }
  }

  @Test func longSearchComparisonsRotateAllSeatsAndHoldThePriorLadderFixed() throws {
    let experiment = try NeuralExperiment(["compare", "1", "8317", "compactTree", "26", "26", "26"])
    let games = experiment.schedule()
    let challenger = Entrant.deep(.compactTree)
    #expect(games.count == 4)
    for seat in Player.allCases {
      #expect(games.count { $0.seats[seat.rawValue] == challenger } == 1)
    }
    let results = games.map {
      PlayedTable(
        seats: $0.seats, scores: Scores(blue: 3, yellow: 2, red: 1, green: 0),
        moves: [19, 19, 19, 19], nearDeadline: [0, 0, 0, 0])
    }
    let fit = try NeuralResults(games: results).ratings(entrants: [challenger], fixed: 26)
    #expect(fit.rounded == Level.allCases.prefix(26).map(\.elo) + [2357])
    #expect(try #require(fit.gapErrors.last) > 0)
  }

  @Test func theAdoptionRunBalancesEverySeatAcrossDirectAndMixedTables() throws {
    let experiment = try NeuralExperiment(["--cpu", "gate", "8", "253", "tree", "26"])
    let games = experiment.schedule()
    #expect(games.count == 32)
    #expect(Set(games.map(\.seed)).count == 32)
    for player in Player.allCases {
      let column = games.map { $0.seats[player.rawValue].name }
      #expect(column.count { $0 == "tree" } == 8)
      #expect(column.count { $0 == "26" } == 18)
      #expect(column.count { $0 == "25" } == 4)
      #expect(column.count { $0 == "24" } == 2)
    }
    #expect(games.count { $0.seats.count { $0.name == "26" } == 3 } == 16)
  }

  @Test func aCustomModelCanOnlyReplaceNamedChallengers() throws {
    let args = ["--cpu", "--model", "Refined.aimodel"]
    let experiment = try NeuralExperiment(args + ["compare", "1", "5", "tree", "26", "26", "25"])
    #expect(experiment.cpuOnly)
    #expect(experiment.asset?.lastPathComponent == "Refined.aimodel")
    #expect(experiment.entrants.filter(\.isExperiment).map(\.name) == ["tree"])
    #expect(throws: CalibrationError.invalidArguments) {
      try NeuralExperiment(args + ["benchmark", "1", "5", "26"])
    }
    #expect(throws: CalibrationError.invalidArguments) {
      try NeuralExperiment(args + ["compare", "1", "5", "26", "26", "25", "24"])
    }
  }

  @Test func placementValidationKeepsTheProxyInBlueAndUsesFreshGames() throws {
    let experiment = try NeuralExperiment(["seats", "17", "23", "25", "24", "26", "23"])
    let games = experiment.schedule()
    #expect(games.count == 17)
    #expect(Set(games.map(\.seed)).count == 17)
    #expect(games.allSatisfy { $0.seats == experiment.entrants })
  }

  @Test func aDrawnComparisonKeepsAllTwentyFourRatingsFixed() throws {
    let candidate = Entrant.neural(.immediate8)
    let scores = Scores(blue: -3, yellow: -3, red: -2, green: -5)
    let game = PlayedTable(
      seats: [candidate, .champion, .champion, .champion], scores: scores,
      moves: [19, 19, 20, 18], nearDeadline: [0, 0, 0, 0])
    let comparison = Matchup([game], player: candidate, against: .champion)
    #expect(comparison.wins == 1)
    #expect(comparison.losses == 1)
    #expect(comparison.draws == 1)
    #expect(comparison.gap == 0)
    let fit = try NeuralResults(games: [game]).ratings(entrants: [candidate])
    let anchors = Level.allCases.prefix(24).map(\.elo)
    #expect(fit.rounded == anchors + [try #require(anchors.last)])
  }

  @Test func comparisonsAtOneTableShareTheSameUncertaintyCluster() throws {
    let challenger = Entrant.neural(.reply16)
    let seats: [Entrant] = [challenger, .champion, .champion, .champion]
    let results = [1, -1].map { score in
      PlayedTable(
        seats: seats, scores: Scores(blue: score, yellow: 0, red: 0, green: 0),
        moves: [19, 19, 19, 19], nearDeadline: [0, 0, 0, 0])
    }
    let record = Matchup(results, player: challenger, against: .champion)
    #expect(record.count == 6)
    #expect(record.gap == 0)
    #expect(abs(record.error - 245.674) < 0.01)
  }

  @Test(arguments: [
    ["rate", "0", "22"], ["duel", "4", "23"], ["duel", "4", "23", "24"],
    ["table", "1", "4", "immediate8", "23"], ["benchmark", "1", "22", "missing"],
  ])
  func invalidExperimentsCannotStartSelfPlay(_ arguments: [String]) {
    #expect(throws: CalibrationError.invalidArguments) { try NeuralExperiment(arguments) }
  }
}
