import KadoRules
import Testing

struct MoveGenerationTests {
  @Test func anchorGenerationMatchesExhaustiveCoordinateSearchWithoutDuplicates() throws {
    var position = Position()
    var ply = 0
    while let player = position.turn {
      let legal = position.legalMoves()
      let generated = Set(legal)
      #expect(generated.count == legal.count)
      #expect(position.playablePieces(for: player) == Set(legal.map(\.piece)))
      if ply < 4 || ply.isMultiple(of: 7) {
        let expected = exhaustiveMoves(in: position, for: player)
        #expect(generated.subtracting(expected).isEmpty)
        #expect(expected.subtracting(generated).isEmpty)
      }
      try #require(legal.isEmpty == false)
      try position.play(legal[(ply * 163 + 37) % legal.count])
      ply += 1
    }
    for player in Player.allCases {
      #expect(exhaustiveMoves(in: position, for: player).isEmpty)
    }
  }

  private func exhaustiveMoves(in position: Position, for player: Player) -> Set<Move> {
    var blocked = Set(position.occupied)
    var contact = Set<Cell>()
    let own = position[player].cells
    if own.isEmpty { contact.insert(player.start) }
    for cell in own {
      for step in [-1, 1] {
        blocked.insert(Cell(row: cell.row + step, column: cell.column))
        blocked.insert(Cell(row: cell.row, column: cell.column + step))
        for other in [-1, 1] {
          contact.insert(Cell(row: cell.row + step, column: cell.column + other))
        }
      }
    }
    var result: Set<Move> = []
    for piece in position[player].inventory.remaining {
      for orientation in piece.orientations {
        for row in 0...(20 - orientation.height) {
          for column in 0...(20 - orientation.width) {
            let move = Move(orientation: orientation, origin: Cell(row: row, column: column))
            let cells = move.cells
            if cells.contains(where: contact.contains) && blocked.isDisjoint(with: cells) {
              result.insert(move)
            }
          }
        }
      }
    }
    return result
  }
}
