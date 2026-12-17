import KadoRules

package protocol PositionEvaluator: Sendable {
  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate]
}

package struct PositionEstimate: Sendable {
  package static let width = PolicyEncoding.size + 4
  package let components: [Float]

  package init?(components: [Float]) {
    guard components.count == Self.width, components.allSatisfy(\.isFinite) else { return nil }
    self.components = components
  }

  package func margin(for player: Player, relativeTo mover: Player) -> Double {
    let index = (player.rawValue - mover.rawValue + 4) % 4
    return 12 * Double(components[PolicyEncoding.size + index])
  }

  func residual(_ placement: Placement, policy: PolicyEncoding) -> Double {
    policy.indices(for: placement).reduce(0.0) { $0 + Double(components[Int($1)]) }
  }
}
