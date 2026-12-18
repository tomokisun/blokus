import Foundation
import KadoAI
import KadoNeural
import KadoRules
import Testing

struct NetworkTests {
  private struct Reference: Decodable {
    let record: GameRecord
    let plies: [Int]
    let outputs: [Data]
  }

  private func examples() throws -> (inputs: [PositionFeatures], targets: [[Float]]) {
    let url = try #require(Bundle.module.url(forResource: "Reference", withExtension: "json"))
    let games = try JSONDecoder().decode([Reference].self, from: Data(contentsOf: url))
    var inputs = [PositionFeatures]()
    var targets = [[Float]]()
    for game in games {
      for (ply, output) in zip(game.plies, game.outputs) {
        let moves = Array(game.record.moves.prefix(ply))
        let position = try GameRecord(moves: moves).replay()
        let player = try #require(position.turn)
        inputs.append(PositionFeatures(position, perspective: BoardPerspective(player)))
        let bytes = PositionEstimate.width * MemoryLayout<Float>.stride
        try #require(output.count == bytes)
        var values = [Float](repeating: 0, count: PositionEstimate.width)
        _ = values.withUnsafeMutableBytes { output.copyBytes(to: $0) }
        targets.append(values)
      }
    }
    try #require(inputs.count == 16)
    return (inputs, targets)
  }

  @Test(arguments: [1, 4])
  func concurrentCallsKeepEachBoardsOwnPrediction(_ parallelism: Int) async throws {
    let (inputs, targets) = try examples()
    let model = try await KadoNetwork.prewarm(cpuOnly: false, parallelism: parallelism)
    try await withThrowingTaskGroup(of: Void.self) { group in
      for worker in 0..<4 {
        group.addTask {
          for iteration in 0..<32 {
            let size = iteration.isMultiple(of: 2) ? 1 : 4
            let indices = (0..<size).map { (worker * 4 + iteration + $0) % inputs.count }
            let results = try await model.evaluate(indices.map { inputs[$0] })
            try #require(results.count == size)
            let errors = zip(results, indices).flatMap { result, index in
              zip(result.components, targets[index]).map { abs($0 - $1) }
            }
            try #require(errors.allSatisfy { $0 < 0.0001 })
          }
        }
      }
      try await group.waitForAll()
    }
  }

  @Test func bundledFunctionsAgreeWithHeldOutPyTorchPositions() async throws {
    let (inputs, targets) = try examples()
    var backends: [(String, any PositionEvaluator)] = [
      ("default", try await KadoNetwork.prewarm()),
      ("CPU", try await KadoNetwork.prewarm(cpuOnly: true)),
    ]
    #if os(macOS)
      backends.append(("Simulator", try SimulatorInference()))
    #endif
    for (name, network) in backends {
      let boards = inputs
      async let full = network.evaluate(boards)
      async let single = network.evaluate([boards[0]])
      async let short = network.evaluate(Array(boards.prefix(3)))
      let (batch, singles, partial) = try await (full, single, short)
      #expect(batch.count == inputs.count)
      #expect(singles.count == 1)
      #expect(partial.count == 3)
      for actual in [batch, singles, partial] {
        let pairs = zip(actual, targets).flatMap { prediction, reference in
          zip(prediction.components, reference).map { abs($0 - $1) }
        }
        let maximum = try #require(pairs.max())
        print(
          name, "examples", actual.count, "max abs", maximum, "MAE",
          pairs.reduce(0, +) / Float(pairs.count))
        #expect(maximum < 0.0001)
      }
    }
  }
}
