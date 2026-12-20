import KadoAI
import Testing

@testable import KadoNeural

private struct MarkedLane: SpatialEvaluator {
  let number: Int
  let batchCounts = [1, 2, 4, 8, 16]

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    if number == 0 { await Task.yield() }
    return inputs.map { [$0.context[0], Float(number)] }
  }
}

struct SplitSpatialInferenceTests {
  private let lanes = (0..<4).map { MarkedLane(number: $0) }

  @Test(arguments: [1, 2, 4])
  func fourContiguousGroupsRetainTheOriginalRowOrder(parallelism: Int) async throws {
    let inputs = try (0..<16).map { i in
      try #require(
        PositionFeatures(
          cells: Array(repeating: 0, count: 400), context: Array(repeating: Float(i), count: 208)))
    }
    for cpuOnly in [false, true] {
      let model = try SplitSpatialInference(
        cpu: lanes, wide: cpuOnly ? nil : MarkedLane(number: 4), parallelism: parallelism)
      for count in 0...16 {
        let actual = try await model.predict(Array(inputs.prefix(count)))
        let size = (count + 3) / 4
        let expected = (0..<count).map { i in
          [Float(i), Float(cpuOnly || count <= 8 ? i / size : 4)]
        }
        #expect(actual == expected)
      }
    }
  }

  @Test func anIncompleteSetOfCPUSpecializationsDoesNotRun() {
    #expect(throws: NetworkError.self) {
      try SplitSpatialInference(cpu: Array(lanes.prefix(3)), wide: nil)
    }
  }
}
