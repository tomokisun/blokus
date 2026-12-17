extension Position {
  public func assistedMove(near proposed: Move) -> Move? {
    if isLegal(proposed) { return proposed }
    for offset in Self.nearestOffsets {
      let origin = proposed.origin.translated(by: offset)
      let candidate = Move(orientation: proposed.orientation, origin: origin)
      if isLegal(candidate) { return candidate }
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
