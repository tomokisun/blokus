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
  #if canImport(CoreAI)
    private let backend: CoreAIInference
  #elseif targetEnvironment(simulator)
    private let backend: SimulatorInference
  #endif

  @concurrent
  public static func prewarm() async throws -> Self {
    try await prewarm(cpuOnly: false)
  }

  @concurrent
  package static func prewarm(cpuOnly: Bool, parallelism: Int = 1) async throws -> Self {
    try Task.checkCancellation()
    #if canImport(CoreAI)
      guard let url = Bundle.module.url(forResource: "Kado", withExtension: "aimodel") else {
        throw NetworkError.assetMissing
      }
      var instances = [CoreAIFunctions]()
      for _ in 0..<max(1, min(4, parallelism)) {
        let functions = try await CoreAIFunctions(url: url, cpuOnly: cpuOnly)
        try await warm(functions)
        instances.append(functions)
      }
      return Self(backend: CoreAIInference(instances))
    #elseif targetEnvironment(simulator)
      let simulator = try SimulatorInference()
      try await warm(simulator)
      return Self(backend: simulator)
    #endif
  }

  private static func warm(_ evaluator: some PositionEvaluator) async throws {
    let opening = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    _ = try await evaluator.evaluate([opening])
    _ = try await evaluator.evaluate(Array(repeating: opening, count: evaluator.batchSize))
  }

  @concurrent
  package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try await backend.evaluate(inputs)
  }
}
