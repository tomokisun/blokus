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

  @Test func bundledFunctionsAgreeWithHeldOutPyTorchPositions() async throws {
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
