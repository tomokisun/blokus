import KadoRules

package struct PolicyCandidate: Sendable {
  package let placement: Placement
  package let prior: Float

  package static func ranked(in position: Position, for player: Player, limit: Int = .max) -> [Self] {
    let territory = Territory(position, for: player)
    let placements = position.placements()
    func scored(_ move: Placement) -> Self {
      Self(placement: move, prior: Float(territory.value(of: move)))
    }
    guard limit > 0 else { return [] }
    guard limit < placements.count else {
      return placements.map(scored).sorted { $0.prior > $1.prior }
    }
    var top = placements.prefix(limit).map(scored).sorted { $0.prior > $1.prior }
    for placement in placements.dropFirst(limit) {
      let candidate = scored(placement)
      guard candidate.prior > top[limit - 1].prior else { continue }
      var low = 0
      var high = limit - 1
      while low < high {
        let middle = (low + high) / 2
        if candidate.prior > top[middle].prior {
          high = middle
        } else {
          low = middle + 1
        }
      }
      top.removeLast()
      top.insert(candidate, at: low)
    }
    return top
  }
}
