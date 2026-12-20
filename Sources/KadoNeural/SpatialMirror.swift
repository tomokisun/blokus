#if targetEnvironment(simulator) || os(macOS)
  import Accelerate
  import CryptoKit
  import Foundation
  import KadoAI

  private struct Parameters: Decodable {
    struct Layer: Decodable {
      let weight: Int
      let bias: Int
      let shape: [Int]
      let half: Bool
    }
    let sha256: String
    let width: Int
    let blocks: Int
    let half: Bool
    let layers: [String: Layer]
  }

  private struct SpatialGraph {
    let bytes: Data
    let metadata: Parameters

    init(asset: URL) throws {
      let index = asset.deletingPathExtension().appendingPathExtension("json")
      metadata = try JSONDecoder().decode(Parameters.self, from: Data(contentsOf: index))
      bytes = try Data(contentsOf: asset.appendingPathComponent("main.mlirb"))
      let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
      guard digest == metadata.sha256, metadata.width == 48, metadata.blocks == 4, !metadata.half
      else { throw NetworkError.invalidTensor }
      for layer in metadata.layers.values {
        guard !layer.half, [2, 4].contains(layer.shape.count),
          layer.shape.allSatisfy({ (1...1024).contains($0) }),
          layer.weight >= 0, layer.weight <= bytes.count - layer.shape.reduce(1, *) * 4,
          layer.bias >= 0, layer.bias <= bytes.count - layer.shape[0] * 4
        else { throw NetworkError.invalidTensor }
      }
    }

    private func read(_ offset: Int, _ count: Int) -> [Float] {
      bytes.withUnsafeBytes { buffer in
        (0..<count).map { buffer.loadUnaligned(fromByteOffset: offset + $0 * 4, as: Float.self) }
      }
    }

    func make(_ count: Int) throws -> BNNSGraph.Context {
      typealias Tensor = BNNSGraph.Builder.Tensor<Float>
      let width = metadata.width
      var required = [
        "stem.0", "inventory.0", "policy.0.0", "policy.2", "owners.0.0", "owners.2",
        "summary.0", "places", "margins",
      ]
      for i in 0..<metadata.blocks {
        required += ["tower.\(i).first.0", "tower.\(i).second.0"]
        if i % 2 == 1 { required.append("tower.\(i).global_bias") }
      }
      guard required.allSatisfy({ metadata.layers[$0] != nil }) else {
        throw NetworkError.invalidTensor
      }
      return try BNNSGraph.makeContext(options: .init(useSingleThread: true)) { graph in
        let builder = graph
        func layer(_ name: String, _ input: Tensor) -> Tensor {
          let spec = metadata.layers[name]!
          let shape = spec.shape
          let weights = builder.constant(
            values: read(spec.weight, shape.reduce(1, *)), shape: shape)
          let bias = builder.constant(values: read(spec.bias, shape[0]), shape: [shape[0]])
          if shape.count == 2 { return input.linear(weight: weights, bias: bias) }
          return input.conv(weight: weights, strides: [1, 1], bias: bias, padding: .same)
        }
        func pool(_ x: Tensor) -> [Tensor] {
          [
            x.mean(axes: [2, 3], keepDimensions: false),
            x.maximum(axes: [2, 3], keepDimensions: false),
          ]
        }
        let board = builder.argument(
          name: "board", dataType: Float.self, shape: [count, 24, 20, 20])
        let context = builder.argument(name: "context", dataType: Float.self, shape: [count, 208])
        let bias = layer("inventory.0", context).relu()
        var x = (layer("stem.0", board) + bias.reshape(to: [count, width, 1, 1])).relu()
        for i in 0..<metadata.blocks {
          let branch = layer("tower.\(i).first.0", x).relu()
          var residual = layer("tower.\(i).second.0", branch)
          if i % 2 == 1 {
            let input = builder.concatenate(pool(branch), axis: 1)
            let offset = layer("tower.\(i).global_bias", input)
            residual = residual + offset.reshape(to: [count, width, 1, 1])
          }
          x = (x + residual).relu()
        }
        let policy = layer("policy.2", layer("policy.0.0", x).relu())
        let owners = layer("owners.2", layer("owners.0.0", x).relu())
        let occupied = board[0..<count, 0..<4, 0..<20, 0..<20]
        let available = Float(1) - occupied.sum(axes: [1], keepDimensions: true)
        let future = owners.softmax(axis: 1)[0..<count, 0..<4, 0..<20, 0..<20] * available
        let expected = (occupied + future).sum(axes: [2, 3], keepDimensions: false)
        let summary = layer("summary.0", builder.concatenate(pool(x) + [bias], axis: 1)).relu()
        let score = layer("margins", summary) + expected / Float(12)
        let centered = score - score.mean(axes: [1], keepDimensions: true)
        return [
          builder.concatenate(
            [
              policy.reshape(to: [count, SpatialOutput.actions]), layer("places", summary),
              centered,
              owners.reshape(to: [count, 2000]),
            ], axis: 1)
        ]
      }
    }
  }

  package actor SpatialMirror: SpatialEvaluator {
    private let graphs: [Int: BNNSGraph.Context]
    package nonisolated let batchCounts: [Int]

    package init(asset: URL) throws {
      let graph = try SpatialGraph(asset: asset)
      batchCounts = SplitSpatialInference.sizes
      graphs = try Dictionary(uniqueKeysWithValues: batchCounts.map { ($0, try graph.make($0)) })
    }

    package func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
      var result = [[Float]]()
      for start in stride(from: 0, to: inputs.count, by: 16) {
        try Task.checkCancellation()
        let batch = inputs[start..<min(inputs.count, start + 16)]
        let count = batchCounts.first { $0 >= batch.count }!
        let graph = graphs[count]!
        let width = SpatialOutput.width
        var board = [Float](repeating: 0, count: count * BoardTensor.stride)
        var context = [Float]()
        var predictions = [Float](repeating: 0, count: width * count)
        board.withUnsafeMutableBufferPointer { buffer in
          for i in 0..<count {
            let entry = batch[batch.startIndex + i % batch.count]
            context += entry.context
            BoardTensor.write(entry, into: buffer.baseAddress!.advanced(by: i * BoardTensor.stride))
          }
        }
        try board.withUnsafeMutableBufferPointer { board in
          try context.withUnsafeMutableBufferPointer { context in
            try predictions.withUnsafeMutableBufferPointer { output in
              let arguments = graph.argumentNames().map { key in
                switch key {
                case "board": board
                case "context": context
                default: output
                }
              }
              try graph.executeFunction(arguments: arguments)
            }
          }
        }
        for i in 0..<batch.count {
          result.append(Array(predictions[(i * width)..<((i + 1) * width)]))
        }
      }
      return result
    }
  }
#endif
