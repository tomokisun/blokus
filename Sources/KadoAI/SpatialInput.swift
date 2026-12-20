import KadoRules

extension PositionFeatures {
  package init?(cells: [UInt32], context: [Float]) {
    guard cells.count == Self.area, context.count == Self.contextSize,
      context.allSatisfy(\.isFinite), cells.allSatisfy({ $0 < 1 << Self.planes })
    else { return nil }
    self.cells = cells
    self.context = context
  }
}

package enum SpatialOutput {
  package static let actions = 91 * PositionFeatures.area
  package static let places = actions
  package static let margins = places + 16
  package static let ownership = margins + 4
  package static let width = ownership + 5 * PositionFeatures.area
}

package protocol SpatialEvaluator: Sendable {
  var batchCounts: [Int] { get }
  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]]
  func predict(_ inputs: [PositionFeatures], before deadline: ContinuousClock.Instant) async throws
    -> [[Float]]
}

extension SpatialEvaluator {
  package var batchCounts: [Int] { [1, 4, 16] }

  package func predict(_ inputs: [PositionFeatures], before deadline: ContinuousClock.Instant)
    async throws -> [[Float]]
  {
    try await predict(inputs)
  }
}
