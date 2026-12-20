import Foundation
import KadoAI

#if canImport(CoreAI)
  import CoreAI

  package struct SpatialNetwork: SpatialEvaluator {
    private let functions: [Int: InferenceFunction]
    package let batchCounts: [Int]

    package init(asset: URL, cpuOnly: Bool) async throws {
      let options: SpecializationOptions = cpuOnly ? .cpuOnly : .default
      let model = try await AIModel.specialize(contentsOf: asset, options: options)
      let names = [1: "main", 2: "pair", 4: "batch", 8: "octet", 16: "wide"]
      batchCounts = SplitSpatialInference.sizes
      functions = try Dictionary(
        uniqueKeysWithValues: batchCounts.map { count in
          let name = names[count]!
          guard let function = try model.loadFunction(named: name) else {
            throw NetworkError.missingFunction(name)
          }
          return (count, function)
        })
    }

    @concurrent
    package func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
      var result = [[Float]]()
      result.reserveCapacity(inputs.count)
      for start in stride(from: 0, to: inputs.count, by: 16) {
        try Task.checkCancellation()
        let slice = inputs[start..<min(start + 16, inputs.count)]
        let count = batchCounts.first { $0 >= slice.count }!
        let function = functions[count]!
        let tensors = try Self.arrays(slice, count: count)
        var output = try await function.run(inputs: tensors)
        let width = SpatialOutput.width
        guard let tensor = output.remove("prediction")?.ndArray,
          tensor.scalarType == .float32, tensor.shape == [count, width]
        else { throw NetworkError.invalidTensor }
        let view = tensor.view(as: Float.self)
        guard view.isContiguous else { throw NetworkError.invalidTensor }
        view.withUnsafePointer { ptr, _, _ in
          for i in 0..<slice.count {
            result.append(
              Array(UnsafeBufferPointer(start: ptr.advanced(by: i * width), count: width)))
          }
        }
      }
      try Task.checkCancellation()
      return result
    }

    private static func arrays(_ inputs: ArraySlice<PositionFeatures>, count: Int) throws
      -> [String: NDArray]
    {
      var board = NDArray(shape: [count, PositionFeatures.planes, 20, 20], scalarType: .float32)
      var context = NDArray(shape: [count, PositionFeatures.contextSize], scalarType: .float32)
      let spatial = board.mutableView(as: Float.self)
      guard spatial.isContiguous else { throw NetworkError.invalidTensor }
      spatial.withUnsafeMutablePointer { pointer, _, _ in
        for index in 0..<count {
          let sample = inputs[inputs.startIndex + index % inputs.count]
          BoardTensor.write(sample, into: pointer.advanced(by: index * BoardTensor.stride))
        }
      }
      let inventory = context.mutableView(as: Float.self)
      guard inventory.isContiguous else { throw NetworkError.invalidTensor }
      inventory.withUnsafeMutablePointer { pointer, _, _ in
        for index in 0..<count {
          let sample = inputs[inputs.startIndex + index % inputs.count]
          sample.context.withUnsafeBufferPointer { values in
            pointer.advanced(by: index * PositionFeatures.contextSize).update(
              from: values.baseAddress!, count: values.count)
          }
        }
      }
      return ["board": board, "context": context]
    }
  }
#endif
