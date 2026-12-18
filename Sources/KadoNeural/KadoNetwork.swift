import Foundation
import KadoAI
import KadoRules

public enum NetworkError: Error {
  case assetMissing
  case missingFunction(String)
  case invalidTensor
}

extension PolicyWeights {
  var resource: String {
    switch self {
    case .original: "Kado"
    case .refined: "KadoTree"
    }
  }

  #if targetEnvironment(simulator) || os(macOS)
    var digest: String {
      switch self {
      case .original: SimulatorParameters.digest
      case .refined: "543e805bdab5fd7f25a4fbf8bc7067b8c0d1bf1cf9d3345a6588321876f16ee8"
      }
    }
  #endif
}

public struct KadoNetwork: PositionEvaluator {
  package let batchSize = 4
  private let models: [PolicyWeights: any PositionEvaluator]

  @concurrent
  public static func prewarm() async throws -> Self {
    try await prewarm(cpuOnly: false)
  }

  @concurrent
  package static func prewarm(cpuOnly: Bool, parallelism: Int = 1) async throws -> Self {
    var models = [PolicyWeights: any PositionEvaluator]()
    for weights in PolicyWeights.allCases {
      try Task.checkCancellation()
      #if canImport(CoreAI)
        guard let url = Bundle.module.url(forResource: weights.resource, withExtension: "aimodel")
        else { throw NetworkError.assetMissing }
        models[weights] = try await load(url, cpuOnly: cpuOnly, parallelism: parallelism)
      #elseif targetEnvironment(simulator)
        let simulator = try SimulatorInference(weights: weights)
        try await warm(simulator)
        models[weights] = simulator
      #endif
    }
    return Self(models: models)
  }

  static func warm(_ evaluator: some PositionEvaluator) async throws {
    let opening = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    _ = try await evaluator.evaluate([opening])
    _ = try await evaluator.evaluate(Array(repeating: opening, count: evaluator.batchSize))
  }

  package func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? {
    models[weights]
  }

  @concurrent
  package func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    guard let model = models[.original] else { throw NetworkError.assetMissing }
    return try await model.evaluate(inputs)
  }
}
