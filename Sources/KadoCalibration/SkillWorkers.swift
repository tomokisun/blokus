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
      try await withThrowingTaskGroup(of: (Int, [Output]).self) { group in
        for worker in 0..<count {
          group.addTask {
            var results = [Output]()
            for index in stride(from: worker, to: inputs.count, by: count) {
              try Task.checkCancellation()
              results.append(try await operation(inputs[index]))
            }
            return (worker, results)
          }
        }
        var ordered = [Output?](repeating: nil, count: inputs.count)
        for try await (worker, results) in group {
          for (offset, result) in results.enumerated() {
            ordered[worker + count * offset] = result
          }
        }
        return ordered.map { $0! }
      }
    }
  }
}
