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
    let scale = try #require(LevelScale(ratings: (0..<20).map { 800 + $0 * 60 }))
    let tuner = TableTuner(scale: scale, workers: 1)
    let initial = TableOffsets(rival: 90, yellow: -30, green: -90)
    let candidates = tuner.neighborhood(of: initial)
    #expect(candidates.first?.offsets == initial)
    #expect(candidates.count == 8)
    #expect(Set(candidates.map(\.fixtures)).count == candidates.count)
    #expect(candidates.allSatisfy { $0.fixtures.first?.proxy == PlayerProfile.startingLevel })
  }

  @Test func parallelGameSchedulingDoesNotChangeOutcomes() async throws {
    let sample = Array(SelfPlay.schedule(rounds: 1, seed: 796).prefix(8))
    let serial = try await SelfPlay.play(sample, workers: 1)
    let parallel = try await SelfPlay.play(sample, workers: 3)
    #expect(serial == parallel)
  }
}
