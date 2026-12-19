import Foundation
import KadoRules
import Testing

@testable import Kado

@MainActor
struct AdaptiveLiftTests {
  private let board = CGRect(x: 10, y: 80, width: 360, height: 360)

  private func shifted(_ move: Move, by rows: Int, across columns: Int = 0) -> Move {
    Move(
      orientation: move.orientation,
      origin: Cell(row: move.origin.row + rows, column: move.origin.column + columns))
  }

  @Test(arguments: [-1, 1])
  func learnedHeightIsFrozenDuringTheDragAndLeavesTheBottomStartAndLoupeReachable(_ direction: Int)
    throws
  {
    let draft = PlacementModel()
    let move = Move(orientation: Piece.v3.initialOrientation, origin: Cell(row: 6, column: 6))
    for _ in 0..<12 {
      draft.habits.lift.recordCorrection(from: shifted(move, by: direction), to: move)
    }
    let point = CGPoint(x: board.midX, y: board.midY)
    draft.drag(
      facing: move.orientation, source: .zero, finger: point, board: board, position: Position())
    let geometry = draft.geometry(side: board.width)
    #expect(geometry.clearance == (direction == 1 ? 44 : 24))
    draft.habits.lift = LiftPreference()
    #expect(geometry.clearance == draft.geometry(side: board.width).clearance)
    for facing in Piece.allCases.flatMap(\.orientations) {
      let finger = CGPoint(x: board.width / 2, y: 154)
      let lifted = geometry.liftedCenter(at: finger, facing: facing)
      #expect(lifted.y + CGFloat(facing.height) * geometry.unit / 2 <= finger.y - 24)
      let low = CGPoint(x: 9, y: board.width - 9)
      let slide = try #require(geometry.proposal(at: low, facing: facing))
      #expect(slide.origin.row + facing.height == Cell.boardSize)
      #expect(slide.origin.column == 0)
      #expect(geometry.loupe(for: slide, avoiding: low) != nil)
      #expect(!geometry.canMeasureLift(of: slide, at: low))
    }
    draft.cancel()
    #expect(draft.geometry(side: board.width).clearance == 28)
  }

  #if DEBUG
    enum Retry: CaseIterable { case plan, drag, tap }

    @Test(arguments: Retry.allCases)
    func onlyConfirmedCorrectionsAfterARetryOrAnAdjustedPlanTeachTheLift(_ input: Retry)
      async throws
    {
      let plan = input == .plan
      var saved = try (plan ? Scenario.thinking : Scenario.midgame).state()
      let match = try #require(saved.match)
      let geometry = DragGeometry(viewport: BoardViewport(), side: board.width)
      let choices = match.board.legalMoves(for: match.human)
      let offset = plan ? 1 : 2
      let final = try #require(
        choices.first { candidate in
          let drop = shifted(candidate, by: offset, across: plan ? -1 : 0)
          guard drop.isOnBoard,
            geometry.canMeasureLift(of: drop, at: geometry.touchForPreview(of: drop))
          else { return false }
          if plan { return match.board.canPlace(drop, for: match.human) }
          return match.board.assistedMove(near: drop, for: match.human) == nil
        })
      let drop = shifted(final, by: offset, across: plan ? -1 : 0)
      saved.habits.lift.recordCorrection(from: drop, to: final)
      let model = GameModel(store: .temporary, archive: saved, paced: false) { position, _, _ in
        position.legalMoves().first { reply in
          !reply.cells.contains { drop.cells.contains($0) || final.cells.contains($0) }
        }
      }
      model.play()
      defer { model.home() }
      let draft = model.draft
      func release(_ move: Move) {
        let touch = geometry.touchForPreview(of: move)
        let point = CGPoint(x: board.minX + touch.x, y: board.minY + touch.y)
        draft.drag(
          facing: move.orientation, source: .zero, finger: point, board: board,
          position: match.board)
        #expect(draft.preview == move)
        draft.drop(at: point, board: board, to: model)
      }
      release(drop)
      #expect(draft.habits.lift.extraClearance == 0)
      if plan {
        #expect(draft.preview == drop)
        draft.step(.up, in: match.board)
        draft.step(.right, in: match.board)
        #expect(draft.preview == final)
        await model.waitForTurns()
        #expect(draft.habits.lift.extraClearance == 0)
        draft.commit(to: model, side: board.width)
      } else {
        #expect(draft.lift?.returning == true)
        draft.returned()
        if input == .tap {
          draft.select(final.piece, in: match.board)
          draft.show(final, in: match.board)
          draft.commit(to: model, side: board.width)
        } else {
          release(final)
        }
      }
      #expect(model.match?.history.last?.move == final)
      #expect(draft.habits.lift.extraClearance == 2)
    }
  #endif
}
