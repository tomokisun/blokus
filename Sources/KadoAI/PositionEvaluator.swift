import KadoRules

package enum PolicyWeights: CaseIterable, Sendable {
  case original
  case refined
}

package protocol PositionEvaluator: Sendable {
  var batchSize: Int { get }
  var spatialEvaluator: (any SpatialEvaluator)? { get }
  var splitSpatialEvaluator: (any SpatialEvaluator)? { get }
  func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)?
  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate]
}

extension PositionEvaluator {
  package var spatialEvaluator: (any SpatialEvaluator)? { nil }
  package var splitSpatialEvaluator: (any SpatialEvaluator)? { spatialEvaluator }

  package func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? {
    weights == .original ? self : nil
  }
}

package struct PositionEstimate: Sendable {
  private static let ownMap = PolicyEncoding.size + 4
  private static let emptyMap = ownMap + PositionFeatures.area
  package static let width = emptyMap + PositionFeatures.area
  package let components: [Float]

  package init?(components: [Float]) {
    guard components.count == Self.width, components.allSatisfy(\.isFinite) else { return nil }
    self.components = components
  }

  package func margin(for player: Player, relativeTo mover: Player) -> Double {
    let index = (player.rawValue - mover.rawValue + 4) % 4
    return 12 * Double(components[PolicyEncoding.size + index])
  }

  func priorityAdjustment(
    for placement: Placement, encoding: PolicyEncoding, level: NeuralLevel, scale: Double,
    fullPolicy: Bool = false
  ) -> Double {
    if level == .defend || level == .capture {
      return priorityAdjustment(
        for: encoding.indices(for: placement), level: level, scale: scale, fullPolicy: fullPolicy)
    }
    var residual = 0.0
    encoding.forEachIndex(of: placement) { residual += Double(components[$0]) }
    let strength = level == .forecast || fullPolicy ? 1.0 : 0.55
    return strength * residual / scale
  }

  func priorityAdjustment(
    for indices: [UInt16], level: NeuralLevel, scale: Double, fullPolicy: Bool = false
  ) -> Double {
    let residual = indices.reduce(0.0) { $0 + Double(components[Int($1)]) }
    let strength = level == .forecast || fullPolicy ? 1.0 : 0.55
    let base = strength * residual / scale
    guard level == .defend || level == .capture else { return base }
    var own = 0.0
    var rival = 0.0
    var lost = 0.0
    for index in indices {
      let cell = Int(index)
      if cell < PositionFeatures.area {
        let probability = Double(components[Self.ownMap + cell])
        own += probability
        rival += 1 - probability - Double(components[Self.emptyMap + cell])
      } else if cell < 2 * PositionFeatures.area {
        lost += Double(components[Self.ownMap + cell - PositionFeatures.area])
      }
    }
    switch level {
    case .defend: return base + 0.65 * rival - 1.35 * lost
    case .capture: return base + 1.5 * own
    default: return base
    }
  }
}
