import Foundation
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct BoardExplorerTests {
  @Test(arguments: Player.allCases)
  func aSeatOpensItsOwnDetailsFirst(_ player: Player) {
    let destination = DetailDestination.player(player)
    #expect(destination.selectedPlayer == player)
    #expect(destination.players.first == player)
    #expect(Set(destination.players) == Set(Player.allCases))
    #expect(destination.players.count == 4)
  }

  @Test func theStarDoesNotClaimAUniqueStrongestPlayerAtATiedTable() throws {
    let table = try JSONDecoder().decode(
      ComputerTable.self, from: Data(#"{"yellow":24,"red":24,"green":22}"#.utf8))
    #expect(table.rivalLegend == Words.sharedRivalHelp)
    #expect(PlayerProfile().nextTable.rivalLegend == Words.rivalHelp)
  }

  @Test func aPreviewSpeaksThePlacementAndCellsBeforeTheNumberOfOtherOptions() throws {
    let match = Match(table: PlayerProfile().nextTable, seed: 12)
    let moves = match.options[.v5]
    let move = try #require(moves.first)
    let placement = [Words.label(move.piece), Words.valid] + move.cells.map(\.spoken)
    let spoken = match.describe(move, candidate: nil)
    #expect(spoken.hasPrefix(placement.joined(separator: Words.listSeparator)))
    #expect(spoken.hasSuffix(Words.choices(moves.count)))
    let position = PlacementModel.Candidate(number: 1, count: moves.count, turned: false)
    let browsing = match.describe(move, candidate: position)
    let heading = [Words.label(move.piece), Words.candidateNumber(1, moves.count), Words.valid]
    #expect(browsing.hasPrefix(heading.joined(separator: Words.listSeparator)))
  }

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

  #if DEBUG
    @Test func theFinalCardSelectsTheActualLastMoveAndDoesNotDuplicateItInAnyList() throws {
      let match = try #require(try Scenario.finalBoard.state().match)
      let last = try #require(match.history.last)
      #expect(last.id == 66)
      #expect(last.player == .blue)
      let destination = DetailDestination.move(last.id)
      let explorer = BoardExplorer(
        match: match, preview: nil, section: destination.section,
        selectedMoveID: destination.selectedMoveID)
      #expect(explorer.selectedMove == last)
      #expect(explorer.focus == last.move.cells.first)
      let listed = [last] + explorer.replies + explorer.otherMoves
      #expect(listed.map(\.id).sorted() == match.history.map(\.id))
    }

    @Test(arguments: Player.allCases)
    func legalContactLightsAreExactSharedVertices(_ player: Player) throws {
      let match = try #require(try Scenario.midgame.state(human: player).match)
      for candidate in match.board.legalMoves(for: player) {
        let vertices = match.contacts(at: candidate)
        #expect(!vertices.isEmpty)
        for vertex in vertices {
          let cells = [
            Cell(row: vertex.row - 1, column: vertex.column - 1),
            Cell(row: vertex.row, column: vertex.column - 1),
            Cell(row: vertex.row - 1, column: vertex.column),
            vertex,
          ]
          #expect(cells.contains(where: match.humanState.cells.contains))
          #expect(cells.contains(where: candidate.cells.contains))
        }
      }
      #expect(match.contacts(at: try #require(match.history.first?.move)).isEmpty)
    }

    @Test func everySpokenMidgameCandidateSurvivesInspectionAndPlacesTheAnnouncedCells() throws {
      let match = try #require(try Scenario.midgame.state().match)
      let original = Set(match.position[.blue].cells)
      let draft = PlacementModel()
      var visited = Set<Move>()
      for piece in Piece.allCases where match.options.contains(piece) {
        draft.select(piece, in: match.position)
        for _ in match.options[piece] {
          draft.cycle(match.options, side: 355)
          let proposed = try #require(draft.preview)
          let candidate = try #require(draft.candidate)
          let spoken = match.describe(proposed, candidate: candidate)
          let explorer = BoardExplorer(match: match, preview: proposed, section: .squares)
          #expect(explorer.focus == proposed.cells.first)
          #expect(spoken.contains(Words.candidateNumber(candidate.number, candidate.count)))
          #expect(draft.inspect(explorer.focus, in: match.position))
          #expect(draft.candidate == candidate)
          #expect(draft.selected == proposed.orientation)
          let inspected = try #require(draft.preview)
          #expect(inspected == proposed)
          var played = match
          try played.play(inspected)
          let actual = Set(played.position[.blue].cells).subtracting(original)
          #expect(actual == Set(proposed.cells))
          #expect(actual.allSatisfy { spoken.contains($0.spoken) })
          visited.insert(inspected)
        }
      }
      #expect(visited.count == 411)
      #expect(visited == Set(match.position.legalMoves()))
    }
  #endif

  @Test func anInspectorEditMovesTheSameOccupiedCellWithNoMagneticTranslation() throws {
    let position = Position()
    let draft = PlacementModel()
    draft.select(.l4, in: position)
    draft.cycle(PlayOptions(position), side: 355)
    let initial = try #require(draft.preview)
    let reference = try #require(initial.cells.first)
    let edited = Cell(row: reference.row, column: reference.column + 1)
    #expect(draft.inspect(edited, in: position))
    let moved = try #require(draft.preview)
    #expect(moved.cells.first == edited)
    #expect(moved.orientation == initial.orientation)
    #expect(position.isLegal(moved) == false)
    #expect(draft.candidate == nil)
    let impossible = try #require(
      Player.allCases.map(\.start).first {
        draft.anchoredMove(covering: $0) == nil
      })
    #expect(draft.inspect(impossible, in: position) == false)
    #expect(draft.preview == moved)
  }

  @Test func selectedPieceOrientationDescriptorsDistinguishEveryFacing() {
    for piece in Piece.allCases {
      #expect(Set(piece.orientations.map(\.arrangement)).count == piece.orientations.count)
    }
  }
}
