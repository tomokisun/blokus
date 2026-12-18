import KadoMatchmaking
import KadoRules
import SwiftUI
import Testing

@testable import Kado

@MainActor
struct SeatedInputTests {
  private func opening(_ human: Player) throws -> Match {
    var game = Match(table: PlayerProfile().nextTable.assigning(Seating(human: human)), seed: 274)
    while !game.isHumanTurn {
      try game.play(try #require(game.position.legalMoves().first))
    }
    return game
  }

  @Test(arguments: Player.allCases)
  func draggingOntoTheVisibleBottomLeftCommitsTheOfficialCornerAtBothZooms(_ human: Player) throws {
    for zoom in [1.0, 2.5] {
      let start = try opening(human)
      let model = GameModel(store: .temporary, archive: Archive(match: start))
      model.play()
      let draft = PlacementModel(human: human)
      let bounds = CGRect(x: 10, y: 87, width: 355, height: 355)
      draft.viewport = BoardViewport().zoomed(
        to: zoom, around: CGPoint(x: 0, y: 355), now: CGPoint(x: 0, y: 355), side: 355)
      let half = draft.viewport.unit(355) / 2
      let finger = CGPoint(x: bounds.minX + half, y: bounds.maxY - half)
      draft.drag(
        facing: Piece.monomino.initialOrientation, source: .zero, finger: finger, board: bounds,
        position: start.board)
      #expect(draft.preview?.cells == [Player.blue.start])
      draft.drop(at: finger, board: bounds, to: model)
      let placed = try #require(model.match)
      #expect(placed.game.record.moves.last?.cells == [human.start])
      #expect(placed.history.last?.move.cells == [Player.blue.start])
      #expect(placed.humanState.cells.contains(Player.blue.start))
      model.home()
    }
  }

  @Test(arguments: Player.allCases)
  func theMagnetAndInspectorUseTheSameVisibleAnchorBeforeConfirming(_ human: Player) throws {
    let match = try opening(human)
    let model = GameModel(store: .temporary, archive: Archive(match: match))
    model.play()
    let draft = PlacementModel(human: human)
    let blank = BoardExplorer(match: match, preview: nil, section: .squares)
    #expect(blank.focus == Cell(row: 19, column: 0))
    draft.select(.monomino, in: match.board)
    draft.target(Cell(row: 18, column: 1), in: match.board)
    let preview = try #require(draft.preview)
    #expect(preview.origin == Player.blue.start)
    let explorer = BoardExplorer(match: match, preview: preview, section: .squares)
    #expect(explorer.row == 20 && explorer.column == 1)
    #expect(draft.inspect(explorer.focus, in: match.board))
    draft.commit(to: model, side: 355)
    let placed = try #require(model.match)
    let last = try #require(placed.history.last)
    #expect(last.player == human)
    #expect(last.spoken.contains(Cell(row: 19, column: 0).spoken))
    #expect(placed.game.record.moves.last?.origin == human.start)
    model.home()
  }

  #if DEBUG
    @Test(arguments: Player.allCases)
    func everyMidgameCandidateKeepsItsSpokenCoordinatesAndCanonicalSquares(_ human: Player) throws {
      let sample = try #require(try RecordedGame.library().last)
      var match = Match(
        table: PlayerProfile().nextTable.assigning(Seating(human: human)), seed: sample.seed)
      for move in sample.record.moves.prefix(32 + human.rawValue) { try match.play(move) }
      try #require(match.isHumanTurn)
      let board = match.board
      let canonical = Set(match.position.legalMoves())
      var found = Set<Move>()
      let draft = PlacementModel(human: human)
      for piece in Piece.allCases where match.options.contains(piece) {
        draft.select(piece, in: board)
        for _ in match.options[piece] {
          draft.cycle(match.options, side: 355)
          let preview = try #require(draft.preview)
          let ordinal = try #require(draft.candidate)
          let spoken = match.describe(preview, candidate: ordinal)
          let explorer = BoardExplorer(match: match, preview: preview, section: .squares)
          try #require(draft.inspect(explorer.focus, in: board))
          try #require(draft.preview == preview && draft.candidate == ordinal)
          let move = match.perspective.canonical(preview)
          try #require(canonical.contains(move))
          let projected = Set(move.cells.map(match.perspective.screen))
          try #require(projected == Set(preview.cells))
          try #require(projected.allSatisfy { spoken.contains($0.spoken) })
          found.insert(move)
        }
      }
      #expect(found == canonical)
      for ply in match.history {
        for cell in ply.move.cells {
          #expect(board[ply.player].cells.contains(cell))
          #expect(match.position[ply.player].cells.contains(match.perspective.canonical(cell)))
        }
      }
    }
  #endif
}
