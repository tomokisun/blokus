import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import KadoCalibration

struct TableTunerTests {
  @Test func sharedFirstCountsForBothTargetsAndTiedRivalsEarnHalfAPoint() {
    var results = Placements()
    results.record(Scores(blue: 15, yellow: 0, red: 15, green: -15))
    results.record(Scores(blue: -5, yellow: -5, red: 20, green: -6))
    results.record(Scores(blue: -4, yellow: -3, red: -5, green: 15))
    #expect(results.games == 3)
    #expect(results.firstRate == 1.0 / 3)
    #expect(results.topTwoRate == 2.0 / 3)
    #expect(results.rivalRate == 0.5)
  }

  @Test func normalAndReliefTablesUseWholeShuffledCyclesWhileWelcomeIsAlwaysBlue() {
    for mode in TableMode.allCases {
      let seats = TableTuner.seating(mode, games: 96, seed: 7421)
      #expect(TableTuner.seating(mode, games: 96, seed: 7421) == seats)
      if mode == .welcome {
        #expect(seats.allSatisfy { $0.human == .blue })
        #expect(Set(seats).count == 6)
      } else {
        for start in stride(from: 0, to: 96, by: 4) {
          #expect(Set(seats[start..<(start + 4)].map(\.human)) == Set(Player.allCases))
        }
        #expect(Set(seats.map(\.rival)) == Set(Player.allCases))
      }
    }
  }

  @Test func everyRoleUsesItsOwnLevelsAndRivalComparisonRegardlessOfPlayOrder() {
    let proxy = Level.strongest
    let opponents = PlayerProfile().nextTable
    var results = TableResults()
    for seat in TableTuner.seating(.normal, games: 24, seed: 374) {
      let table = opponents.assigning(seat)
      let fixture = Fixture(proxy: proxy, table: table)
      #expect(fixture.levels[seat.human] == proxy)
      #expect(fixture.levels[seat.rival] == table.rival)
      var scores = Scores(blue: 0, yellow: 0, red: 0, green: 0)
      scores[seat.human] = 20
      scores[seat.rival] = 20
      results.record(scores, seating: seat)
    }
    #expect(results.aggregate.games == 24)
    for player in Player.allCases {
      #expect(results.bySeat[player].games == 6)
      #expect(results.bySeat[player].firstRate == 1)
      #expect(results.bySeat[player].rivalRate == 0.5)
    }
  }

  @Test func finerSearchKeepsTheOriginalAndSimulatesEachDistinctSetOfSeatsOnce() throws {
    let scale = try #require(LevelScale(ratings: Level.allCases.indices.map { 800 + $0 * 60 }))
    let tuner = TableTuner(scale: scale, workers: 1)
    let initial = TableOffsets(rival: 90, firstOther: -30, secondOther: -90)
    let candidates = tuner.neighborhood(of: initial)
    #expect(candidates.first?.offsets == initial)
    #expect(candidates.count == 8)
    #expect(Set(candidates.map(\.fixtures)).count == candidates.count)
    #expect(candidates.allSatisfy { $0.fixtures.first?.proxy == PlayerProfile.startingLevel })
  }

  @Test func refiningTheNormalTableChecksExactAndNeighboringEstimatesAtTheSameStrengths() throws {
    let scale = try #require(LevelScale(ratings: Level.allCases.map(\.elo)))
    let tuner = TableTuner(scale: scale, workers: 1)
    let offsets = TableMode.normal.offsets
    let option = tuner.normalCandidate(offsets)
    #expect(option.anchored.count == 16)
    #expect(option.estimated.count == 5 * option.anchored.count)
    #expect(option.estimated.starts(with: option.anchored))
    for fixture in option.anchored {
      let estimates = option.estimated.filter { $0.proxy == fixture.proxy }
      #expect(estimates.count == 5)
      for (f, delta) in zip(estimates, [0, -60, -30, 30, 60]) {
        #expect(f.table == scale.table(at: Double(f.proxy.elo + delta), offsets: offsets))
      }
    }
  }

  @Test func parallelGameSchedulingDoesNotChangeOutcomes() async throws {
    let low = Array(Level.allCases.prefix(4))
    let levels = Seats(blue: low[0], yellow: low[1], red: low[2], green: low[3])
    let sample = (796..<804).map { Match(levels: levels, seed: UInt64($0)) }
    let serial = try await SelfPlay.play(sample, workers: 1)
    let parallel = try await SelfPlay.play(sample, workers: 3)
    #expect(serial == parallel)
  }
}
