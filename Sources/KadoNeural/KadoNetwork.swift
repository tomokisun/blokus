import CoreAI
import Foundation
import KadoAI
import KadoRules

public enum NetworkError: Error {
  case assetMissing
  case missingFunction(String)
  case invalidTensor
}

public struct KadoNetwork: PositionEvaluator {
  package let batchSize = 4
  private let single: InferenceFunction
  private let batch: InferenceFunction

  @concurrent
  public static func prewarm() async throws -> Self {
    try await prewarm(cpuOnly: false)
  }

  @concurrent
  package static func prewarm(cpuOnly: Bool, asset: URL? = nil) async throws -> Self {
    try Task.checkCancellation()
    guard let url = asset ?? Bundle.module.url(forResource: "Kado", withExtension: "aimodel") else {
      throw NetworkError.assetMissing
    }
    let options: SpecializationOptions = cpuOnly ? .cpuOnly : .default
    let model = try await AIModel.specialize(contentsOf: url, options: options)
    try Task.checkCancellation()
    guard let single = try model.loadFunction(named: "main") else {
      throw NetworkError.missingFunction("main")
    }
    guard let batch = try model.loadFunction(named: "batch") else {
      throw NetworkError.missingFunction("batch")
    }
    let network = Self(single: single, batch: batch)
    let opening = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    _ = try await network.evaluate([opening])
    _ = try await network.evaluate(Array(repeating: opening, count: network.batchSize))
    return network
  }

  @concurrent
  package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try Task.checkCancellation()
    var results: [PositionEstimate] = []
    for start in stride(from: 0, to: inputs.count, by: batchSize) {
      let slice = inputs[start..<min(start + batchSize, inputs.count)]
      let count = slice.count == 1 ? 1 : batchSize
      let function = count == 1 ? single : batch
      let tensors = try Self.tensors(slice, count: count)
      var outputs = try await function.run(inputs: tensors)
      try Task.checkCancellation()
      guard let tensor = outputs.remove("prediction")?.ndArray,
        tensor.scalarType == .float32, tensor.shape == [count, PositionEstimate.width]
      else { throw NetworkError.invalidTensor }
      let view = tensor.view(as: Float.self)
      for index in 0..<slice.count {
        let values: [Float]
        if view.isContiguous {
          values = view.withUnsafePointer { pointer, _, _ in
            let start = pointer.advanced(by: index * PositionEstimate.width)
            return Array(UnsafeBufferPointer(start: start, count: PositionEstimate.width))
          }
        } else {
          var row: [Float] = []
          row.reserveCapacity(PositionEstimate.width)
          for column in 0..<PositionEstimate.width {
            row.append(view[scalarAt: [index, column]])
          }
          values = row
        }
        guard let estimate = PositionEstimate(components: values) else {
          throw NetworkError.invalidTensor
        }
        results.append(estimate)
      }
    }
    return results
  }

  private static func tensors(_ inputs: ArraySlice<PositionFeatures>, count: Int) throws
    -> [String: NDArray]
  {
    var board = NDArray(shape: [count, PositionFeatures.planes, 20, 20], scalarType: .float32)
    var context = NDArray(shape: [count, PositionFeatures.contextSize], scalarType: .float32)
    let spatial = board.mutableView(as: Float.self)
    guard spatial.isContiguous else { throw NetworkError.invalidTensor }
    spatial.withUnsafeMutablePointer { pointer, _, _ in
      for index in 0..<count {
        let sample = inputs[inputs.startIndex + index % inputs.count]
        for plane in 0..<PositionFeatures.planes {
          let offset = (index * PositionFeatures.planes + plane) * PositionFeatures.area
          for (cell, bits) in sample.cells.enumerated() {
            pointer[offset + cell] = Float((bits >> plane) & 1)
          }
        }
      }
    }
    let inventory = context.mutableView(as: Float.self)
    guard inventory.isContiguous else { throw NetworkError.invalidTensor }
    inventory.withUnsafeMutablePointer { pointer, _, _ in
      for index in 0..<count {
        let sample = inputs[inputs.startIndex + index % inputs.count]
        for (offset, value) in sample.context.enumerated() {
          pointer[index * PositionFeatures.contextSize + offset] = value
        }
      }
    }
    return ["board": board, "context": context]
  }
}
