import Foundation
import KadoAI
import KadoNeural
import KadoRules
import Testing

struct RefinedNetworkTests {
  private struct Example: Decodable {
    let record: GameRecord
    let plies: [Int]
    let outputs: [Data]
  }

  @Test func eachBackendReturnsTheRefinedCheckpointOnlyWhenSelected() async throws {
    let url = try #require(Bundle.module.url(forResource: "Refined", withExtension: "json"))
    let samples = try JSONDecoder().decode([Example].self, from: Data(contentsOf: url))
    var inputs = [PositionFeatures]()
    var targets = [Float]()
    for sample in samples {
      for (ply, output) in zip(sample.plies, sample.outputs) {
        let position = try GameRecord(moves: Array(sample.record.moves.prefix(ply))).replay()
        inputs.append(
          PositionFeatures(position, perspective: BoardPerspective(try #require(position.turn))))
        var row = [Float](repeating: 0, count: PositionEstimate.width)
        try #require(output.count == row.count * MemoryLayout<Float>.stride)
        _ = row.withUnsafeMutableBytes { output.copyBytes(to: $0) }
        targets += row
      }
    }
    try #require(inputs.count == 16)
    var backends = [any PositionEvaluator]()
    for cpu in [false, true] {
      let network = try await KadoNetwork.prewarm(cpuOnly: cpu)
      let original = try await network.evaluate([inputs[0]])[0].components
      #expect(zip(original, targets).contains { abs($0 - $1) > 0.01 })
      backends.append(try #require(network.evaluator(for: .refined)))
    }
    #if os(macOS)
      backends.append(try SimulatorInference(weights: .refined))
    #endif
    for backend in backends {
      for count in [1, 3, 16] {
        let values = try await backend.evaluate(Array(inputs.prefix(count)))
        try #require(values.count == count)
        let errors = zip(values.flatMap(\.components), targets).map { abs($0 - $1) }
        let maximum = try #require(errors.max())
        print("Refined", count, "max abs", maximum)
        #expect(maximum < 0.0001)
      }
    }
  }
}
