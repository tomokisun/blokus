import KadoAI

struct SplitSpatialInference: SpatialEvaluator {
  static let laneCount = 4
  private let cpu: [any SpatialEvaluator]
  private let wide: (any SpatialEvaluator)?
  private let parallelism: Int
  static let sizes = [1, 2, 4, 8, 16]
  var batchCounts: [Int] { Self.sizes }

  init(cpu: [any SpatialEvaluator], wide: (any SpatialEvaluator)?, parallelism: Int = laneCount)
    throws
  {
    guard cpu.count == Self.laneCount, (1...Self.laneCount).contains(parallelism),
      cpu.allSatisfy({ $0.batchCounts == Self.sizes }),
      wide.map({ $0.batchCounts == Self.sizes }) ?? true
    else { throw NetworkError.invalidTensor }
    self.cpu = cpu
    self.wide = wide
    self.parallelism = parallelism
  }

  @concurrent
  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    try Task.checkCancellation()
    guard !inputs.isEmpty else { return [] }
    if inputs.count > 16 {
      var predictions = [[Float]]()
      predictions.reserveCapacity(inputs.count)
      for start in stride(from: 0, to: inputs.count, by: 16) {
        predictions += try await predict(Array(inputs[start..<min(start + 16, inputs.count)]))
      }
      return predictions
    }
    if let wide, inputs.count > 8 {
      return try await wide.predict(inputs)
    }
    if inputs.count == 1 { return try await cpu[0].predict(inputs) }
    let size = (inputs.count + cpu.count - 1) / cpu.count
    let lanes = (inputs.count + size - 1) / size
    return try await withThrowingTaskGroup(of: (Int, [[Float]]).self) { group in
      var ordered = Array(repeating: [[Float]](), count: lanes)
      for i in 0..<lanes {
        if i >= parallelism, let (index, values) = try await group.next() {
          ordered[index] = values
        }
        try Task.checkCancellation()
        let start = size * i
        let samples = Array(inputs[start..<min(start + size, inputs.count)])
        let model = cpu[i]
        group.addTask {
          try Task.checkCancellation()
          let results = try await model.predict(samples)
          guard results.count == samples.count else { throw NetworkError.invalidTensor }
          return (i, results)
        }
      }
      for try await (i, values) in group { ordered[i] = values }
      try Task.checkCancellation()
      return ordered.flatMap { $0 }
    }
  }
}
