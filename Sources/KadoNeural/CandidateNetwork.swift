import Foundation
import KadoAI
import KadoRules

#if canImport(CoreAI)
  extension CoreAIInference: PositionEvaluator {
    nonisolated var batchSize: Int { 4 }
  }
#endif

extension KadoNetwork {
  @concurrent
  package static func prewarm(cpuOnly: Bool, asset: URL?, parallelism: Int = 1) async throws
    -> any PositionEvaluator
  {
    guard let asset else { return try await prewarm(cpuOnly: cpuOnly, parallelism: parallelism) }
    #if canImport(CoreAI)
      var models = [CoreAIFunctions]()
      let input = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
      for _ in 0..<max(1, min(4, parallelism)) {
        try Task.checkCancellation()
        let pair = try await CoreAIFunctions(url: asset, cpuOnly: cpuOnly)
        _ = try await pair.evaluate([input])
        _ = try await pair.evaluate(Array(repeating: input, count: pair.batchSize))
        models.append(pair)
      }
      return CoreAIInference(models)
    #else
      throw NetworkError.assetMissing
    #endif
  }
}
