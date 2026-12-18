import KadoRules

enum OpeningBook {
  private struct Line {
    let seat: Player
    let second: Move
    let third: Move
    let value: Double

    init(_ seat: Player, _ turn: Int, _ piece: Piece, _ orientation: Int, _ value: Double) {
      func anchor(_ distance: Int) -> Cell {
        Cell(
          row: seat.start.row == 0 ? distance : 17 - distance,
          column: seat.start.column == 0 ? distance : 17 - distance)
      }
      self.seat = seat
      self.second = Move(orientation: Piece.z5.orientations[turn], origin: anchor(3))
      self.third = Move(orientation: piece.orientations[orientation], origin: anchor(6))
      self.value = value
    }
  }

  private static let lines = [
    Line(.blue, 1, .t5, 3, 0.697275),
    Line(.blue, 2, .t5, 3, 0.721029),
    Line(.blue, 2, .v5, 0, 0.729690),
    Line(.yellow, 0, .t5, 0, 0.625422),
    Line(.yellow, 0, .v5, 1, 0.647966),
    Line(.yellow, 3, .t5, 3, 0.715847),
    Line(.yellow, 3, .v5, 1, 0.680579),
    Line(.red, 1, .t5, 0, 0.427241),
    Line(.red, 1, .t5, 1, 0.426455),
    Line(.red, 1, .v5, 2, 0.497615),
    Line(.red, 2, .t5, 0, 0.424348),
    Line(.red, 2, .t5, 1, 0.432208),
    Line(.red, 2, .v5, 2, 0.517520),
    Line(.green, 0, .t5, 1, 0.261348),
    Line(.green, 0, .t5, 2, 0.386736),
    Line(.green, 3, .t5, 1, 0.373885),
    Line(.green, 3, .t5, 2, 0.355955),
    Line(.green, 3, .v5, 3, 0.403511),
  ]

  static func select(in position: Position, for player: Player, reports: ThinkingReports?) -> Move?
  {
    let pieces = position[player].inventory.piecesLeft
    guard pieces == 20 || pieces == 19,
      Player.allCases.allSatisfy({ !position[$0].inventory.contains(.w5) })
    else { return nil }
    var best = [(move: Move, value: Double)]()
    for line in lines where line.seat == player {
      let move: Move
      if pieces == 20 {
        move = line.second
      } else {
        guard line.second.cells.allSatisfy(position[player].cells.contains) else { continue }
        move = line.third
      }
      guard position.isLegal(move) else { continue }
      if let index = best.firstIndex(where: { $0.move == move }) {
        best[index].value = max(best[index].value, line.value)
      } else {
        best.append((move, line.value))
      }
    }
    let ranked = best.sorted { $0.value > $1.value }
    guard let first = ranked.first else { return nil }
    if let reports {
      reports.budget(ranked.count)
      for (move, value) in ranked { reports.scored(move, value: 20 * value) }
    }
    return first.move
  }
}
