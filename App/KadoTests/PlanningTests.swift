import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct PlanningTests {
  private func opening(_ human: Player = .green) -> GameModel {
    let table = PlayerProfile().nextTable.assigning(Seating(human: human))
    let model = GameModel(
      store: .temporary, archive: Archive(match: Match(table: table, seed: 63)), paced: false
    ) { position, _, _ in position.legalMoves().first }
    model.play()
    return model
  }

  @Test(arguments: [Player.yellow, .red, .green])
  func aPlanSurvivesTheOpeningButOnlyExplicitConfirmationUsesIt(_ human: Player) async throws {
    let model = opening(human)
    let draft = model.draft
    let match = try #require(model.match)
    #expect(model.planning)
    draft.select(.l4, in: match.board)
    draft.rotate(in: match.board)
    draft.flip(in: match.board)
    draft.cycle(match.options, side: 360)
    let planned = try #require(draft.preview)
    #expect(planned.cells.contains(Player.blue.start))
    #expect(draft.inspect(try #require(planned.cells.first), in: match.board))
    draft.commit(to: model, side: 360)
    #expect(!model.place(planned))
    #expect(model.match?.history.isEmpty == true)
    #expect(model.match?.decisions.completed.isEmpty == true)
    await model.waitForTurns()
    #expect(model.humanTurn)
    #expect(draft.preview == planned)
    #expect(model.match?.history.count == human.rawValue)
    #expect(model.match?.humanState.inventory.piecesLeft == 21)
    draft.commit(to: model, side: 360)
    #expect(draft.preview == nil)
    #expect(model.match?.history.last?.player == human)
    #expect(model.match?.history.last?.move == planned)
    #expect(model.match?.humanState.inventory.piecesLeft == 20)
    model.home()
  }

  @Test(arguments: [true, false])
  func aDragStartedOnAComputerTurnAlwaysWaitsForConfirmation(_ crossTurn: Bool) async throws {
    let model = opening()
    let board = CGRect(x: 10, y: 90, width: 360, height: 360)
    let position = try #require(model.match?.board)
    let point = CGPoint(x: board.minX + 9, y: board.maxY - 9)
    let draft = model.draft
    draft.drag(
      facing: Piece.monomino.initialOrientation, source: .zero, finger: point,
      board: board, position: position)
    if crossTurn { await model.waitForTurns() }
    draft.drop(at: point, board: board, to: model)
    if !crossTurn { await model.waitForTurns() }
    #expect(model.humanTurn)
    #expect(model.match?.history.count == 3)
    #expect(draft.lift == nil)
    #expect(draft.preview?.origin == Player.blue.start)
    draft.commit(to: model, side: board.width)
    #expect(model.match?.history.count == 4)
    model.home()
  }

  @Test func aReplyCanDisplaceAPlanWithoutPickingADifferentPosition() async throws {
    let (match, plan, reply) = try collision()
    let model = GameModel(store: .temporary, archive: Archive(match: match), paced: false) {
      _, _, _ in reply
    }
    model.play()
    let draft = model.draft
    draft.show(plan, in: match.board)
    #expect(draft.preview == plan)
    await model.waitForTurns()
    #expect(model.humanTurn)
    #expect(draft.blocked == plan)
    #expect(draft.preview == nil)
    #expect(draft.selected == nil)
    #expect(model.match?.history.count == match.history.count + 1)
    #expect(model.match?.humanState.inventory == match.humanState.inventory)
    model.home()
  }

  private func collision() throws -> (Match, Move, Move) {
    let table = PlayerProfile().nextTable
    var match = Match(table: table, seed: 360)
    while let turn = match.position.turn {
      let choices = match.position.legalMoves()
      if turn == .green {
        for reply in choices {
          let cells = Set(reply.cells)
          guard
            let plan = match.board.legalMoves(for: .blue).first(where: {
              !cells.isDisjoint(with: $0.cells)
            })
          else { continue }
          var after = match
          try after.play(reply)
          if after.isHumanTurn { return (match, plan, reply) }
        }
      }
      func reach(_ move: Move) -> Int {
        move.cells.map { abs($0.row - turn.start.row) + abs($0.column - turn.start.column) }.max()
          ?? 0
      }
      try match.play(try #require(choices.max { reach($0) < reach($1) }))
    }
    throw CocoaError(.fileReadCorruptFile)
  }
}
