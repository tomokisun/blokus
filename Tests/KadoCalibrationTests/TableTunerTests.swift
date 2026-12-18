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

  @Test func parallelGameSchedulingDoesNotChangeOutcomes() async throws {
    let low = Array(Level.allCases.prefix(4))
    let levels = Seats(blue: low[0], yellow: low[1], red: low[2], green: low[3])
    let sample = (796..<804).map { Match(levels: levels, seed: UInt64($0)) }
    let serial = try await SelfPlay.play(sample, workers: 1)
    let parallel = try await SelfPlay.play(sample, workers: 3)
    #expect(serial == parallel)
  }
}
