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
  package static func prewarm(cpuOnly: Bool) async throws -> Self {
    try Task.checkCancellation()
    #if canImport(CoreAI)
      guard let url = Bundle.module.url(forResource: "Kado", withExtension: "aimodel") else {
        throw NetworkError.assetMissing
      }
      let network = Self(backend: try await CoreAIInference(url: url, cpuOnly: cpuOnly))
    #elseif targetEnvironment(simulator)
      let network = Self(backend: try SimulatorInference())
    #endif
    let opening = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    _ = try await network.evaluate([opening])
    _ = try await network.evaluate(Array(repeating: opening, count: network.batchSize))
    return network
  }

  @concurrent
  package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try await backend.evaluate(inputs)
  }
}
