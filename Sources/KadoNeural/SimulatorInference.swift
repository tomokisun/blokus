#if targetEnvironment(simulator) || os(macOS)
  import Accelerate
  import Foundation
  import KadoAI

  package actor SimulatorInference: PositionEvaluator {
    package nonisolated let batchSize = 4
    private let graph: BNNSGraph.Context
    private static let boardSize = PositionFeatures.planes * PositionFeatures.area

    package init() throws {
      guard let url = Bundle.module.url(forResource: "Kado", withExtension: "aimodel") else {
        throw NetworkError.assetMissing
      }
      let program = url.appending(path: "main.mlirb")
      graph = try BNNSGraph.Context(
        compileFromPath: program.path, options: .init(useSingleThread: true))
      for (name, count) in [("main", 1), ("batch", 4)] {
        let lengths = [
          "board": Self.boardSize, "context": PositionFeatures.contextSize,
          "prediction": PositionEstimate.width,
        ]
        guard graph.functionNames.contains(name),
          graph.argumentNames(forFunction: name).count == lengths.count
        else {
          throw NetworkError.missingFunction(name)
        }
        for (key, length) in lengths {
          guard
            let tensor = graph.tensor(
              forFunction: name, argument: key, fillKnownDynamicShapes: true),
            tensor.count == count * length, tensor.data_type == .float
          else {
            throw NetworkError.invalidTensor
          }
        }
      }
    }

    package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
      var results = [PositionEstimate]()
      for start in stride(from: 0, to: inputs.count, by: batchSize) {
        try Task.checkCancellation()
        let slice = inputs[start..<min(start + batchSize, inputs.count)]
        let count = slice.count == 1 ? 1 : batchSize
        let function = count == 1 ? "main" : "batch"
        var board = [Float](repeating: 0, count: Self.boardSize * count)
        var context = [Float]()
        for index in 0..<count {
          let sample = slice[slice.startIndex + index % slice.count]
          context.append(contentsOf: sample.context)
          for plane in 0..<PositionFeatures.planes {
            let offset = (index * PositionFeatures.planes + plane) * PositionFeatures.area
            for cell in sample.cells.indices {
              board[offset + cell] = Float((sample.cells[cell] >> plane) & 1)
            }
          }
        }
        let width = PositionEstimate.width
        var prediction = [Float](repeating: 0, count: width * count)
        try board.withUnsafeMutableBufferPointer { board in
          try context.withUnsafeMutableBufferPointer { context in
            try prediction.withUnsafeMutableBufferPointer { output in
              let buffers = ["board": board, "context": context, "prediction": output]
              let arguments = graph.argumentNames(forFunction: function).compactMap { buffers[$0] }
              guard arguments.count == 3 else { throw NetworkError.invalidTensor }
              try graph.executeFunction(function, arguments: arguments)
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
