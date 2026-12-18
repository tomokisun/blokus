import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct BoardExplorerTests {
  @Test func rowsAndColumnsDescribeRealPiecesNeighborsAndBlueContactsInPlayOrder() throws {
    var match = Match(table: PlayerProfile().nextTable, seed: 12)
    for player in Player.allCases {
      try match.play(Move(orientation: Piece.monomino.initialOrientation, origin: player.start))
    }
    let preview = try #require(match.options[.domino].first)
    let explorer = BoardExplorer(match: match, preview: preview, section: .squares)
    #expect(explorer.replies.map(\.player) == [.yellow, .red, .green])
    #expect(explorer.otherMoves.map(\.player) == [.blue])
    #expect((explorer.replies + explorer.otherMoves).map(\.id).sorted() == match.history.map(\.id))
    #expect(explorer.focus == preview.cells.first)
    #expect(explorer.describe(Cell(row: 18, column: 1)) == Words.openCorner)
    #expect(match.connections(to: preview) == [Player.blue.start])
    #expect(match.describe(preview, candidate: nil).contains(Player.blue.start.spoken))
    #expect(Cell(row: 10, column: 10).neighbors.count == 8)
    for player in Player.allCases {
      explorer.inspect(player.start)
      #expect(explorer.ply(at: explorer.focus)?.player == player)
      #expect(explorer.describe(explorer.focus).contains(Words.single))
      #expect(explorer.focus.neighbors.count == 3)
    }
    explorer.row = 1
    explorer.column = 20
    #expect(explorer.focus == Player.red.start)
    explorer.inspect(Cell(row: -1, column: -1))
    #expect(explorer.focus == Player.red.start)
  }

  @Test func selectedPieceOrientationDescriptorsDistinguishEveryFacing() {
    for piece in Piece.allCases {
      #expect(Set(piece.orientations.map(\.arrangement)).count == piece.orientations.count)
    }
  }
}
