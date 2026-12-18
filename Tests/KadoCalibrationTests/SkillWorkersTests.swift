import KadoAI
import KadoRules
import Testing

@testable import KadoCalibration

struct SkillWorkersTests {
  @Test func concurrentRunsCanShareTheBudgetWithoutOverfillingTheInferenceQueue() {
    #expect(SkillWorkers.concurrencyLimit(requested: 0) == 1)
    #expect(SkillWorkers.concurrencyLimit(requested: 2) <= 2)
    #expect(SkillWorkers.concurrencyLimit(requested: 20) <= 4)
    #expect(SkillWorkers.concurrencyLimit(requested: nil) <= 4)
  }

  @Test func workersKeepInputOrderAndNeverFanOutWideSearches() async throws {
    let inputs = Array(0..<19)
    let concurrency = Concurrency()
    let results = try await SkillWorkers.map(inputs, workers: 99) { value in
      await concurrency.observe()
      #expect(Opponent.offlineSkillCalibration)
      return value
    }
    #expect(results == inputs)
    #expect(await concurrency.peak <= SkillWorkers.limit)
    #expect(SkillWorkers.limit <= 4)
    #expect(Opponent.offlineSkillCalibration == false)
  }

  private actor Concurrency {
    private var running = 0
    private(set) var peak = 0

    func observe() async {
      running += 1
      peak = max(peak, running)
      await Task.yield()
      running -= 1
    }
  }

  @Test func aMissingModelCannotCauseNeuralCalibrationToMeasureTheSearchFallback() async {
    await #expect(throws: Opponent.ModelUnavailable.self) {
      _ = try await SkillWorkers.map([Level.strongest]) { level in
        try await Opponent(level: level).chooseMove(in: Position(), seed: 314)
      }
    }
  }

  @Test(arguments: [Level(rawValue: 20)!, Level.strongestSearch])
  func limitingSearchConcurrencyPreservesTheSeededOpening(_ level: Level) async throws {
    let position = Position()
    let legalMoves = position.legalMoves()
    let opponent = Opponent(level: level)
    let decision = try #require(try await opponent.chooseMove(in: position, seed: 345))
    #expect(legalMoves.contains(decision))
    let result = try await SkillWorkers.map([UInt64(345)]) { seed in
      try await opponent.chooseMove(in: position, seed: seed)
    }
    #expect(result == [decision])
  }
}
