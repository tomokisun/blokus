#if targetEnvironment(simulator) || os(macOS)
  import Accelerate
  import CryptoKit
  import Foundation
  import KadoAI

  struct SimulatorGraph {
    private typealias Tensor = BNNSGraph.Builder.Tensor<Float>
    private typealias Parameters = SimulatorParameters
    private let program: Data

    init(weights: PolicyWeights) throws {
      guard let url = Bundle.module.url(forResource: weights.resource, withExtension: "aimodel")
      else {
        throw NetworkError.assetMissing
      }
      program = try Data(contentsOf: url.appending(path: "main.mlirb"))
      let digest = SHA256.hash(data: program).map { String(format: "%02x", $0) }.joined()
      guard digest == weights.digest else { throw NetworkError.invalidTensor }
    }

    private func floats(at offset: Int, count: Int) -> [Float] {
      var result = [Float](repeating: 0, count: count)
      _ = result.withUnsafeMutableBytes {
        program.copyBytes(to: $0, from: offset..<(offset + $0.count))
      }
      return result
    }

    func compile(count: Int) throws -> BNNSGraph.Context {
      try BNNSGraph.makeContext(options: .init(useSingleThread: true)) { graph in
        let builder = graph
        func apply(_ layer: Parameters.Layer, _ input: Tensor) -> Tensor {
          let shape = layer.shape
          let weights = builder.constant(
            values: floats(at: layer.weights, count: shape.reduce(1, *)), shape: shape)
          let bias = builder.constant(
            values: floats(at: layer.bias, count: shape[0]), shape: [shape[0]])
          if shape.count == 2 { return input.linear(weight: weights, bias: bias) }
          return input.conv(weight: weights, strides: [1, 1], bias: bias, padding: .same)
        }
        let board = builder.argument(
          name: "board", dataType: Float.self, shape: [count, PositionFeatures.planes, 20, 20])
        let context = builder.argument(
          name: "context", dataType: Float.self, shape: [count, PositionFeatures.contextSize])
        let inventory = apply(Parameters.inventory, context).relu()
        let bias = apply(Parameters.broadcast, inventory).reshape(to: [count, 48, 1, 1])
        var features = (apply(Parameters.stem, board) + bias).relu()
        for (first, second) in Parameters.tower {
          features = (features + apply(second, apply(first, features).relu())).relu()
        }
        let spatial = apply(Parameters.maps, apply(Parameters.spatial, features).relu())
        let summaryInput = builder.concatenate(
          [features.mean(axes: [2, 3], keepDimensions: false), inventory], axis: 1)
        let summary = apply(Parameters.summary, summaryInput).relu()
        let owners = apply(Parameters.owners, apply(Parameters.ownership, features).relu()).softmax(
          axis: 1)
        let occupied = board[0..<count, 0..<4, 0..<20, 0..<20]
        let available = Float(1) - occupied.sum(axes: [1], keepDimensions: true)
        let claims = owners[0..<count, 0..<4, 0..<20, 0..<20] * available
        let expected = (occupied + claims).sum(axes: [2, 3], keepDimensions: false)
        let centered = expected - expected.mean(axes: [1], keepDimensions: true)
        let margins = apply(Parameters.values, summary) + centered / Float(12)
        let prediction = builder.concatenate(
          [
            spatial.reshape(to: [count, 1200]), apply(Parameters.pieces, summary), margins,
            owners[0..<count, 0..<1, 0..<20, 0..<20].reshape(to: [count, 400]),
            owners[0..<count, 4..<5, 0..<20, 0..<20].reshape(to: [count, 400]),
          ], axis: 1)
        return [prediction]
      }
    }
  }
#endif
