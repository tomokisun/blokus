import KadoRules

package struct PolicyCandidate: Sendable {
  package let placement: Placement
  package let prior: Float

  package static func ranked(in position: Position, for player: Player) -> [Self] {
    let territory = Territory(position, for: player)
    return position.placements().map {
      Self(placement: $0, prior: Float(territory.value(of: $0)))
    }.sorted { $0.prior > $1.prior }
  }
}
