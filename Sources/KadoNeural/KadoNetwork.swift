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
  package let spatialEvaluator: (any SpatialEvaluator)?
  package let splitSpatialEvaluator: (any SpatialEvaluator)?

  @concurrent
  public static func prewarm() async throws -> Self {
    try await prewarm(cpuOnly: false)
  }

  @concurrent
  package static func prewarm(cpuOnly: Bool, parallelism: Int = 1) async throws -> Self {
    try await prewarm(cpuOnly: cpuOnly, parallelism: parallelism, spatialAsset: spatialAsset)
  }

  @concurrent
  static func prewarm(
    cpuOnly: Bool, parallelism: Int, spatialAsset: @Sendable () throws -> URL
  ) async throws -> Self {
    let base = try await policies(cpuOnly: cpuOnly, parallelism: parallelism)
    return try await base.addingSpatial(
      cpuOnly: cpuOnly, parallelism: parallelism, spatialAsset: spatialAsset)
  }

  static func policies(cpuOnly: Bool, parallelism: Int) async throws -> Self {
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
    return Self(models: models, spatialEvaluator: nil, splitSpatialEvaluator: nil)
  }

  func addingSpatial(
    cpuOnly: Bool, parallelism: Int, spatialAsset: @Sendable () throws -> URL
  ) async throws -> Self {
    let count = max(1, min(4, parallelism))
    var spatial: SpatialInference?
    var split: SplitSpatialInference?
    do {
      let asset = try spatialAsset()
      let networks = try await Self.warmSpatial(asset, cpuOnly: cpuOnly, count: count)
      spatial = SpatialInference(networks)
      var lanes = cpuOnly ? networks : []
      let extra = SplitSpatialInference.laneCount - lanes.count
      lanes += try await Self.warmSpatial(asset, cpuOnly: true, count: extra)
      split = try SplitSpatialInference(cpu: lanes, wide: cpuOnly ? nil : spatial)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
    }
    return Self(models: models, spatialEvaluator: spatial, splitSpatialEvaluator: split)
  }

  static func spatialAsset() throws -> URL {
    guard let asset = Bundle.module.url(forResource: "KadoSpatial", withExtension: "aimodel")
    else { throw NetworkError.assetMissing }
    return asset
  }

  private static func warmSpatial(_ url: URL, cpuOnly: Bool, count: Int) async throws
    -> [any SpatialEvaluator]
  {
    let opening = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
    var models = [any SpatialEvaluator]()
    for _ in 0..<count {
      try Task.checkCancellation()
      let network = try await loadSpatial(url, cpuOnly: cpuOnly)
      for count in network.batchCounts {
        try Task.checkCancellation()
        _ = try await network.predict(Array(repeating: opening, count: count))
      }
      models.append(network)
    }
    return models
  }

  private static func loadSpatial(_ asset: URL, cpuOnly: Bool) async throws -> any SpatialEvaluator
  {
    #if targetEnvironment(simulator)
      return try SpatialMirror(asset: asset)
    #elseif canImport(CoreAI)
      return try await SpatialNetwork(asset: asset, cpuOnly: cpuOnly)
    #else
      throw NetworkError.assetMissing
    #endif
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
