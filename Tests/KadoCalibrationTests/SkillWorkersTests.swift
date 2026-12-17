import KadoAI
import KadoRules
import Testing

@testable import KadoCalibration

struct SkillWorkersTests {
  @Test func workersKeepInputOrderAndNeverFanOutWideSearches() async throws {
    let inputs = Array(0..<19)
    let results = try await SkillWorkers.map(inputs, workers: 99) { value in
      await Task.yield()
      #expect(Opponent.serialSearch)
      return value
    }
    #expect(results == inputs)
    #expect(SkillWorkers.limit <= 6)
    #expect(Opponent.serialSearch == false)
  }

  @Test func limitingSearchConcurrencyPreservesTheSeededDecision() async throws {
    let opponent = Opponent(level: .strongest)
    let decision = try await opponent.chooseMove(in: Position(), seed: 345)
    let result = try await SkillWorkers.map([UInt64(345)]) { seed in
      try await opponent.chooseMove(in: Position(), seed: seed)
    }
    #expect(result == [decision])
  }
}
