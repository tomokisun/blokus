import Foundation
import KadoAI

enum SkillWorkers {
  static let limit = min(6, ProcessInfo.processInfo.activeProcessorCount)

  static func map<Input: Sendable, Output: Sendable>(
    _ inputs: [Input], workers: Int = limit,
    operation: @escaping @Sendable (Input) async throws -> Output
  ) async throws -> [Output] {
    let count = min(max(1, workers), limit, inputs.count)
    return try await Opponent.$serialSearch.withValue(true) {
      try await withThrowingTaskGroup(of: (Int, Output).self) { group in
        var ordered = [Output?](repeating: nil, count: inputs.count)
        for index in inputs.indices {
          if index >= count, let (slot, result) = try await group.next() {
            ordered[slot] = result
          }
          group.addTask {
            try Task.checkCancellation()
            return (index, try await operation(inputs[index]))
          }
        }
        for try await (index, result) in group { ordered[index] = result }
        return ordered.map { $0! }
      }
    }
  }
}
