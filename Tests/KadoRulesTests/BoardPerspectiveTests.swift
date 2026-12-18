import KadoRules
import Testing

struct BoardPerspectiveTests {
  @Test(arguments: Player.allCases)
  func everyCoordinateAndAllCornersRoundTripWithoutChangingTurnOrder(_ viewer: Player) {
    let view = BoardPerspective(viewer)
    var clockwise = viewer
    for corner in Player.allCases {
      #expect(view.screen(clockwise.start) == corner.start)
      clockwise = clockwise.next
    }
    for row in 0..<Cell.boardSize {
      for column in 0..<Cell.boardSize {
        let cell = Cell(row: row, column: column)
        let visible = view.screen(cell)
        #expect(visible.isOnBoard)
        #expect(view.canonical(visible) == cell)
      }
    }
  }

  @Test(arguments: Player.allCases)
  func rotatingAnAsymmetricOrReflectedPiecePreservesAllOfItsSquares(_ viewer: Player) throws {
    let view = BoardPerspective(viewer)
    for piece in Piece.allCases {
      for orientation in piece.orientations {
        for row in [0, 7, Cell.boardSize - orientation.height] {
          for column in [0, 11, Cell.boardSize - orientation.width] {
            let move = Move(orientation: orientation, origin: Cell(row: row, column: column))
            let shown = view.screen(move)
            try #require(shown.isOnBoard && view.canonical(shown) == move)
            #expect(Set(shown.cells) == Set(move.cells.map(view.screen)))
          }
        }
      }
    }
  }

  @Test(arguments: Player.allCases)
  func aProjectedGameHasExactlyTheSameCandidatesPassesAndScores(_ viewer: Player) throws {
    var game = Position()
    let view = BoardPerspective(viewer)
    var displayed = game.viewed(from: view)
    var count = 0
    while let mover = game.turn {
      let candidates = game.legalMoves()
      let shown = displayed.legalMoves()
      try #require(displayed.turn == mover)
      #expect(Set(shown) == Set(candidates.map(view.screen)))
      let move = candidates[(count * 193 + 13) % candidates.count]
      try displayed.play(view.screen(move))
      try game.play(move)
      #expect(displayed == game.viewed(from: view))
      count += 1
    }
    #expect(game.finalScores == displayed.finalScores)
  }
}
