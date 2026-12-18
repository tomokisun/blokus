extension Position {
  public func assistedMove(near proposed: Move, for player: Player? = nil) -> Move? {
    guard let seat = player ?? turn else { return nil }
    if canPlace(proposed, for: seat) { return proposed }
    for offset in Self.nearestOffsets {
      let origin = proposed.origin.translated(by: offset)
      let candidate = Move(orientation: proposed.orientation, origin: origin)
      if canPlace(candidate, for: seat) { return candidate }
    }
    return nil
  }

  private static let nearestOffsets = [
    Cell(row: -1, column: 0), Cell(row: 0, column: -1),
    Cell(row: 0, column: 1), Cell(row: 1, column: 0),
    Cell(row: -1, column: -1), Cell(row: -1, column: 1),
    Cell(row: 1, column: -1), Cell(row: 1, column: 1),
  ]
}
