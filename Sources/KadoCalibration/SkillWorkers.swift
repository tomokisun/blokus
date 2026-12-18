import Foundation
import KadoAI

enum SkillWorkers {
  static let limit = concurrencyLimit(
    requested: ProcessInfo.processInfo.environment["KADO_SKILL_WORKERS"].flatMap(Int.init))

  static func concurrencyLimit(requested: Int?) -> Int {
    min(4, ProcessInfo.processInfo.activeProcessorCount, max(1, requested ?? 4))
  }

  static func map<Input: Sendable, Output: Sendable>(
    _ inputs: [Input], workers: Int = limit,
    progress: (@Sendable (Int, Int) -> Void)? = nil,
    operation: @escaping @Sendable (Input) async throws -> Output
  ) async throws -> [Output] {
    let count = min(max(1, workers), limit, inputs.count)
    return try await Opponent.$offlineSkillCalibration.withValue(true) {
      try await withThrowingTaskGroup(of: (Int, Output).self) { group in
        var ordered = [Output?](repeating: nil, count: inputs.count)
        var completed = 0
        func record(_ index: Int, _ result: Output) {
          ordered[index] = result
          completed += 1
          progress?(completed, inputs.count)
        }
        for index in inputs.indices {
          if index >= count, let (slot, result) = try await group.next() {
            record(slot, result)
          }
          group.addTask {
            try Task.checkCancellation()
            return (index, try await operation(inputs[index]))
          }
        }
        for try await (index, result) in group { record(index, result) }
        return ordered.map { $0! }
      }
    }
  }
}
