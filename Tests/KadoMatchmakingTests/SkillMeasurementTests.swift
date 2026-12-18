import Foundation
import KadoRules
import Testing

@testable import KadoAI
@testable import KadoMatchmaking

struct SkillMeasurementTests {
  private let first = Scores(blue: 15, yellow: -8, red: -4, green: -7)
  private let fourth = Scores(blue: -15, yellow: -8, red: -4, green: -7)

  @Test func measuringCountsFiveGamesThenShowsTheEstimateAndLastChange() throws {
    var profile = PlayerProfile()
    #expect(profile.lastChange == nil)
    let analyses = try evidence(strong: true)
    for index in 0..<PlayerProfile.measuringGames {
      #expect(profile.isMeasuring)
      #expect(profile.measuringProgress == index)
      #expect(profile.shownRating == nil)
      let change = profile.finish(first, against: profile.nextTable, analyses: analyses)
      #expect(profile.lastChange == change)
      let encoded = try JSONEncoder().encode(profile)
      #expect(try JSONDecoder().decode(PlayerProfile.self, from: encoded) == profile)
    }
    #expect(profile.gamesPlayed == 5)
    #expect(profile.isMeasuring == false)
    #expect(profile.measuringProgress == 5)
    #expect(profile.shownRating == profile.ratingEstimate)
    let change = profile.resign(against: profile.nextTable)
    #expect(profile.measuringProgress == 5)
    #expect(change.delta < 0)
    #expect(profile.lastChange == change)
  }

  @Test func theSecondTableUsesBothMoveQualityAndWelcomeResultsBeforeShowingARating() throws {
    var strong = PlayerProfile()
    var weak = strong
    var lost = strong
    let welcome = strong.nextTable
    let good = try evidence(strong: true)
    strong.finish(first, against: welcome, analyses: good)
    weak.finish(first, against: welcome, analyses: try evidence(strong: false))
    lost.finish(fourth, against: welcome, analyses: good)
    #expect(strong.shownRating == nil)
    #expect(strong.ratingEstimate > lost.ratingEstimate)
    #expect(strong.ratingEstimate > weak.ratingEstimate)
    #expect(strong.nextTable.rival > weak.nextTable.rival)
    #expect(
      strong.nextTable
        == LevelScale.calibrated.table(
          at: strong.ratingEstimate, offsets: TableMode.normal.offsets(at: strong.ratingEstimate)))
  }

  @Test func anOldSaveResumesMeasuringOrShowsTheEstablishedRating() throws {
    for games in [2, 5, 29] {
      let json = """
        {"rating":1320.5,"placements":{"first":\(games - 2),"second":0,"third":0,"fourth":2},
         "consecutiveFourths":2}
        """
      var profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
      #expect(profile.lastChange == nil)
      #expect(profile.ratingEstimate == 1320.5)
      #expect(profile.shownRating == (games < 5 ? nil : 1320.5))
      #expect(profile.measuringProgress == min(games, 5))
      #expect(profile.tableMode == .relief)
      let update = profile.finish(
        first, against: profile.nextTable, analyses: try evidence(strong: true))
      #expect(profile.gamesPlayed == games + 1)
      #expect(profile.lastChange == update)
      #expect(profile.tableMode == .normal)
    }
  }

  @Test func contradictoryMoveQualityCannotReverseAnEstablishedResult() throws {
    var measured = PlayerProfile()
    for _ in 0..<5 { measured.finish(first, against: measured.nextTable) }
    let cases = [
      first, fourth, Scores(blue: -6, yellow: -8, red: -4, green: -7),
      Scores(blue: -7, yellow: -8, red: -4, green: -6),
    ]
    for scores in cases {
      var baseline = measured
      let table = baseline.nextTable
      let result = baseline.finish(scores, against: table)
      for strong in [false, true] {
        var profile = measured
        let change = profile.finish(scores, against: table, analyses: try evidence(strong: strong))
        #expect(abs(change.delta - result.delta) <= 4.000001)
        #expect(change.delta * result.delta >= 0)
        if change.placement == .first { #expect(change.delta >= 0) }
        if change.placement == .fourth { #expect(change.delta <= 0) }
        #expect(profile.shownRating == change.current)
      }
    }
  }

  @Test func evenASharedFirstAgainstWeakerSeatsCannotLowerTheShownRating() throws {
    var profile = PlayerProfile()
    for _ in 0..<5 { profile.finish(first, against: profile.nextTable) }
    let table = ComputerTable(firstOther: .weakest, rival: .weakest, secondOther: .weakest)
    let tie = Scores(blue: -1, yellow: -1, red: -1, green: -1)
    let change = profile.finish(tie, against: table, analyses: try evidence(strong: false))
    #expect(change.placement == .first)
    #expect(change.delta == 0)
  }

  @Test func aNearZeroResultKeepsItsDirectionAndAZeroResultNeverMoves() throws {
    let level = PlayerProfile.startingLevel
    let table = ComputerTable(firstOther: level, rival: level, secondOther: level)
    var profile = PlayerProfile()
    let split = Scores(blue: -5, yellow: -4, red: -5, green: -6)
    for _ in 0..<5 { profile.finish(split, against: table) }
    let good = try evidence(strong: true)
    #expect(profile.finish(split, against: table, analyses: good).delta == 0)
    let near = ComputerTable(firstOther: .weakest, rival: level, secondOther: level)
    var baseline = profile
    let result = baseline.finish(split, against: near)
    let adjusted = profile.finish(split, against: near, analyses: good)
    #expect(result.delta < 0)
    #expect(adjusted.delta > result.delta)
    #expect(adjusted.delta < 0)
  }

  @Test(arguments: [0, 7])
  func excludedResignationsPreserveUncertaintyAndTheFirstVisibleRating(_ decisions: Int) throws {
    let moves = try evidence(strong: false)
    var baseline = PlayerProfile()
    baseline.finish(first, against: baseline.nextTable, analyses: moves)
    var resumed = try JSONDecoder().decode(PlayerProfile.self, from: JSONEncoder().encode(baseline))
    let change = resumed.resign(
      against: resumed.nextTable, analyses: Array(moves.prefix(decisions)))
    #expect(change.delta == 0)
    #expect(resumed.ratingEstimate == baseline.ratingEstimate)
    #expect(resumed.measurement == baseline.measurement)
    #expect(resumed.nextTable == baseline.nextTable)
    #expect(resumed.measuringProgress == 1)
    #expect(resumed.placements.fourth == 1)
    #expect(resumed.consecutiveFourths == 1)
    for _ in 1..<PlayerProfile.measuringGames {
      let table = baseline.nextTable
      baseline.finish(first, against: table, analyses: moves)
      resumed.finish(first, against: table, analyses: moves)
      #expect(resumed.measurement == baseline.measurement)
      #expect(resumed.nextTable == baseline.nextTable)
    }
    #expect(resumed.shownRating == baseline.shownRating)
  }

  @Test func aMeasuredResignationUsesTheNormalFourthPlaceUpdateEvenWithFewDecisions() throws {
    var baseline = PlayerProfile()
    for _ in 0..<5 { baseline.finish(first, against: baseline.nextTable) }
    var resigned = baseline
    let moves = Array(try evidence(strong: false).prefix(7))
    let table = baseline.nextTable
    baseline.finish(fourth, against: table, analyses: moves)
    resigned.resign(against: table, analyses: moves)
    #expect(resigned == baseline)
  }

  @Test func earlyResignationsRecordFourthsButNeverUnlockTheRating() throws {
    var profile = PlayerProfile()
    for _ in 0..<5 { profile.resign(against: profile.nextTable) }
    #expect(profile.gamesPlayed == 5)
    #expect(profile.placements.fourth == 5)
    #expect(profile.consecutiveFourths == 5)
    #expect(profile.measuringProgress == 0)
    #expect(profile.shownRating == nil)
    #expect(profile.tableMode == .relief)
    let data = try JSONEncoder().encode(profile)
    let resumed = try JSONDecoder().decode(PlayerProfile.self, from: data)
    #expect(resumed == profile)
    for _ in 0..<5 { profile.finish(first, against: profile.nextTable) }
    #expect(profile.shownRating == profile.ratingEstimate)
    #expect(profile.gamesPlayed == 10)
  }

  @Test func resigningNeedsEightDistinctInformativeBlueDecisions() throws {
    let analyses = try evidence(strong: true)
    var profile = PlayerProfile()
    let forced = MoveAnalysis(
      player: .blue, move: analyses[0].move, piecesPlaced: 12,
      values: [0, 1], chosen: 1)
    let few = Array(analyses.prefix(7)) + [analyses[0], forced]
    profile.resign(against: profile.nextTable, analyses: few)
    #expect(profile.measuringProgress == 0)
    profile.resign(against: profile.nextTable, analyses: Array(analyses.prefix(8)))
    #expect(profile.measuringProgress == 1)
    #expect(profile.placements.fourth == 2)
    #expect(profile.shownRating == nil)
    let saved = try JSONEncoder().encode(profile)
    #expect(try JSONDecoder().decode(PlayerProfile.self, from: saved) == profile)
  }

  @Test func theFifthEligibleGameProtectsTheFirstVisibleDeltaEvenWithContradictoryEvidence() throws
  {
    let strong = try evidence(strong: true)
    let poor = try evidence(strong: false)
    var warm = PlayerProfile()
    for _ in 0..<4 {
      warm.finish(first, against: warm.nextTable, analyses: strong)
    }
    for scores in [first, Scores(blue: -8, yellow: -8, red: -12, green: -15)] {
      var winner = warm
      let result = winner.finish(scores, against: warm.nextTable, analyses: poor)
      #expect(winner.shownRating == result.current)
      #expect(result.delta >= 0)
    }
    var learning = PlayerProfile()
    for _ in 0..<4 { learning.finish(fourth, against: learning.nextTable, analyses: poor) }
    for scores in [fourth, Scores(blue: -20, yellow: -17, red: -20, green: -9)] {
      var loser = learning
      let result = loser.finish(scores, against: learning.nextTable, analyses: strong)
      #expect(loser.shownRating == result.current)
      #expect(result.delta <= 0)
    }
    let draw = Scores(blue: -30, yellow: -30, red: -30, green: -30)
    #expect(learning.finish(draw, against: learning.nextTable, analyses: strong).delta == 0)
    #expect(warm.resign(against: warm.nextTable, analyses: strong).delta <= 0)
  }

  @Test func sharedFirstCannotLoseAndSharedLastCannotGainAfterMeasuring() throws {
    var established = PlayerProfile()
    for _ in 0..<5 { established.finish(first, against: established.nextTable) }
    let low = ComputerTable(firstOther: .weakest, rival: .weakest, secondOther: .weakest)
    let high = ComputerTable(firstOther: .strongest, rival: .strongest, secondOther: .strongest)
    let jointFirst = Scores(blue: -8, yellow: -8, red: -12, green: -15)
    let jointLast = Scores(blue: -20, yellow: -11, red: -20, green: -9)
    let draw = Scores(blue: -30, yellow: -30, red: -30, green: -30)
    #expect(jointFirst.sharesPlace(.blue))
    #expect(jointLast.isLast(.blue))
    #expect(jointLast.place(of: .blue) == .third)
    for table in [low, high] {
      var profile = established
      let poor = try evidence(strong: false)
      let good = try evidence(strong: true)
      #expect(profile.finish(jointFirst, against: table, analyses: poor).delta >= 0)
      #expect(profile.finish(jointLast, against: table, analyses: good).delta <= 0)
      #expect(profile.finish(draw, against: table, analyses: good).delta == 0)
      #expect(profile.finish(first, against: table, analyses: poor).delta >= 0)
      #expect(profile.finish(fourth, against: table, analyses: good).delta <= 0)
      #expect(profile.resign(against: table, analyses: good).delta <= 0)
    }
  }

  @Test(arguments: Player.allCases)
  func theDealtPlayerAloneSuppliesThePlacementRatingAndEligibleDecisions(_ seat: Player) throws {
    var random = RandomStream(seed: 97)
    let seating = Seating(human: seat, using: &random)
    let own = try evidence(strong: true, seat: seat)
    let someoneElse = try evidence(strong: false, seat: seat.next)
    var profile = PlayerProfile()
    let table = profile.nextTable.assigning(seating)
    profile.resign(against: table, analyses: someoneElse + own.prefix(7))
    #expect(profile.measuringProgress == 0)
    profile.resign(against: table, analyses: someoneElse + own.prefix(8))
    #expect(profile.measuringProgress == 1)
    #expect(profile.consecutiveFourths == 2)
    #expect(profile.lastChange?.human == seat)
    var original = PlayerProfile()
    let originalAnalyses = try evidence(strong: true)
    profile = PlayerProfile()
    var scores = Scores(blue: 0, yellow: 0, red: 0, green: 0)
    scores[seat] = first.blue
    scores[seating.rival] = first.red
    scores[seating.firstOther] = first.yellow
    scores[seating.secondOther] = first.green
    for _ in 0..<7 {
      let table = original.nextTable
      let expected = original.finish(first, against: table, analyses: originalAnalyses)
      let actual = profile.finish(
        scores, against: table.assigning(seating), analyses: someoneElse + own)
      #expect(actual.human == seat)
      #expect(actual.placement == .first)
      #expect(abs(actual.current - expected.current) < 1e-8)
    }
    #expect(profile.placements.first == 7)
    #expect(profile.consecutiveFourths == 0)
    #expect(
      try JSONDecoder().decode(PlayerProfile.self, from: JSONEncoder().encode(profile)) == profile)
  }

  @Test func aHistoricalRatingChangeWithoutAColourIsBlue() throws {
    let data = Data(#"{"placement":2,"previous":1184.8,"current":1190.2}"#.utf8)
    let change = try JSONDecoder().decode(RatingChange.self, from: data)
    #expect(change.human == .blue)
    #expect(change.placement == .second)
  }

  private func evidence(strong: Bool, seat: Player = .blue) throws -> [MoveAnalysis] {
    let move = try #require(Position().legalMoves().first)
    let values = (0..<128).map(Double.init)
    return (0..<16).map { turn in
      MoveAnalysis(
        player: seat, move: move, piecesPlaced: turn, values: values,
        chosen: strong ? values.count - 1 : 0, matchesReplySearch: turn < 8 ? strong : nil,
        analyserID: GamePerformance.analyserID)
    }
  }
}
