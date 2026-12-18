#if targetEnvironment(simulator) || os(macOS)
  import Accelerate
  import Foundation
  import KadoAI

  package actor SimulatorInference: PositionEvaluator {
    package nonisolated let batchSize = 4
    private let single: BNNSGraph.Context
    private let batch: BNNSGraph.Context

    package init(weights: PolicyWeights = .original) throws {
      let model = try SimulatorGraph(weights: weights)
      single = try model.compile(count: 1)
      batch = try model.compile(count: batchSize)
      for (graph, count) in [(single, 1), (batch, batchSize)] {
        let names = graph.argumentNames()
        guard names.count == 3, names.contains("board"), names.contains("context") else {
          throw NetworkError.invalidTensor
        }
        for key in names {
          let size =
            switch key {
            case "board": BoardTensor.stride
            case "context": PositionFeatures.contextSize
            default: PositionEstimate.width
            }
          guard let tensor = graph.tensor(argument: key, fillKnownDynamicShapes: true),
            tensor.count == count * size, tensor.data_type == .float
          else { throw NetworkError.invalidTensor }
        }
      }
    }

    package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
      var results = [PositionEstimate]()
      for start in stride(from: 0, to: inputs.count, by: batchSize) {
        try Task.checkCancellation()
        let slice = inputs[start..<min(start + batchSize, inputs.count)]
        let count = slice.count == 1 ? 1 : batchSize
        let graph = count == 1 ? single : batch
        var board = [Float](unsafeUninitializedCapacity: BoardTensor.stride * count) { data, size in
          for index in 0..<count {
            let sample = slice[slice.startIndex + index % slice.count]
            BoardTensor.write(sample, into: data.baseAddress!.advanced(by: index * BoardTensor.stride))
          }
          size = data.count
        }
        var context = [Float]()
        context.reserveCapacity(count * PositionFeatures.contextSize)
        for index in 0..<count {
          context.append(contentsOf: slice[slice.startIndex + index % slice.count].context)
        }
        let width = PositionEstimate.width
        var prediction = [Float](repeating: 0, count: width * count)
        try board.withUnsafeMutableBufferPointer { board in
          try context.withUnsafeMutableBufferPointer { context in
            try prediction.withUnsafeMutableBufferPointer { output in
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
        try Task.checkCancellation()
        for index in 0..<slice.count {
          let values = prediction[(index * width)..<((index + 1) * width)]
          guard let estimate = PositionEstimate(components: Array(values)) else {
            throw NetworkError.invalidTensor
          }
          results.append(estimate)
        }
      }
      return results
    }
  }
#endif
