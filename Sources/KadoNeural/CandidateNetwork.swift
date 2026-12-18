import Foundation
import KadoAI

#if canImport(CoreAI)
  extension CoreAIInference: PositionEvaluator {
    nonisolated var batchSize: Int { 4 }
  }

  extension KadoNetwork {
    static func load(_ url: URL, cpuOnly: Bool, parallelism: Int) async throws -> CoreAIInference {
      var models = [CoreAIFunctions]()
      for _ in 0..<max(1, min(4, parallelism)) {
        try Task.checkCancellation()
        let pair = try await CoreAIFunctions(url: url, cpuOnly: cpuOnly)
        try await warm(pair)
        models.append(pair)
      }
      return CoreAIInference(models)
    }
  }
#endif

extension KadoNetwork {
  @concurrent
  package static func prewarm(cpuOnly: Bool, asset: URL?, parallelism: Int = 1) async throws
    -> any PositionEvaluator
  {
    guard let asset else { return try await prewarm(cpuOnly: cpuOnly, parallelism: parallelism) }
    #if canImport(CoreAI)
      return try await load(asset, cpuOnly: cpuOnly, parallelism: parallelism)
    #else
      throw NetworkError.assetMissing
    #endif
  }
}
