import KadoRules
import Testing

func move(_ piece: Piece, _ row: Int, _ column: Int, vertical: Bool = false) -> Move {
  let facing = piece.initialOrientation
  return Move(
    orientation: vertical ? facing.rotatedClockwise() : facing,
    origin: Cell(row: row, column: column)
  )
}

struct PositionTests {
  @Test func allFourPlayersOpenClockwiseFromTheirOwnCornersAndHaveIndependentInventories() throws {
    var position = Position()
    let openings: [(Player, Int, Int)] = [
      (.blue, 19, 0), (.yellow, 0, 0), (.red, 0, 19), (.green, 19, 19),
    ]
    for (player, row, column) in openings {
      let start = Cell(row: row, column: column)
      #expect(position.turn == player)
      #expect(player.start == start)
      #expect(Array(position[player].openCorners) == [start])
      #expect(position[player].inventory.piecesLeft == 21)
      #expect(position.legalMoves().allSatisfy { $0.cells.contains(start) })
      let before = position
      #expect(throws: RuleViolation.mustCoverStart) { try position.play(move(.v3, 1, 1)) }
      #expect(position == before)
      try position.play(move(.monomino, row, column))
      #expect(position[player].inventory.piecesLeft == 20)
      #expect(position[player].inventory.lastPiece == .monomino)
      #expect(position[player].score == -88)
    }
    #expect(position.turn == .blue)
    #expect(position.occupied.count == 4)
    #expect(position.finalScores == nil)
  }

  @Test func cornerContactIsRequiredAndCannotExcuseAnEdgeOrOverlap() throws {
    var position = Position()
    for player in Player.allCases {
      try position.play(Move(orientation: Piece.monomino.initialOrientation, origin: player.start))
    }
    let before = position
    #expect(throws: RuleViolation.missingCorner) { try position.play(move(.domino, 7, 4)) }
    #expect(throws: RuleViolation.sharesEdge) { try position.play(move(.domino, 18, 0)) }
    #expect(throws: RuleViolation.overlap) { try position.play(move(.domino, 19, 0)) }
    #expect(throws: RuleViolation.pieceAlreadyUsed) { try position.play(move(.monomino, 18, 1)) }
    #expect(position == before)
    try position.play(move(.domino, 18, 1))
    #expect(position[.blue].score == -86)
    #expect(position[.blue].inventory.lastPiece == .domino)
  }

  @Test func otherColoursMayShareEdgesButCannotOverlap() throws {
    var position = Position()
    for opening in [
      move(.i5, 15, 0, vertical: true), move(.i5, 0, 0, vertical: true),
      move(.i5, 0, 15), move(.i5, 19, 15),
      move(.i4, 11, 1, vertical: true), move(.i4, 5, 1, vertical: true),
      move(.monomino, 1, 14), move(.monomino, 18, 14),
    ] {
      try position.play(opening)
    }
    #expect(throws: RuleViolation.overlap) { try position.play(move(.domino, 8, 1)) }
    try position.play(move(.i3, 8, 2, vertical: true))
    #expect(position[.blue].cells.contains(Cell(row: 8, column: 2)))
    #expect(position[.yellow].cells.contains(Cell(row: 8, column: 1)))
    #expect(position[.yellow].openCorners.contains(Cell(row: 9, column: 2)) == false)
  }

  @Test(arguments: [
    move(.domino, -1, 3), move(.i5, 19, -1), move(.i5, 4, 16), move(.o4, 19, 0),
    move(.monomino, 20, 0), move(.domino, 4, Int.max), move(.v3, Int.min, 0),
  ])
  func offBoardOriginsAndOverhangingShapesAreRejected(_ placement: Move) {
    var position = Position()
    #expect(position.isLegal(placement) == false)
    #expect(throws: RuleViolation.outOfBounds) { try position.play(placement) }
  }
}
