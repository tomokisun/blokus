import Foundation
import KadoRules
import Testing

@testable import Kado

@MainActor
struct AdaptiveGuidanceTests {
  @Test func glidingAcrossIllegalSquaresCountsOnlyTheReleaseAndRetryingAfterRelaunchStillHelps()
    throws
  {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ArchiveStore(file: folder.appending(path: "session.json"))
    let model = GameModel(store: store)
    model.play()
    let draft = model.draft
    let board = CGRect(x: 10, y: 80, width: 360, height: 360)
    for row in 3...15 {
      let finger = CGPoint(x: board.midX, y: board.minY + CGFloat(row) * 18)
      draft.drag(
        facing: Piece.monomino.initialOrientation, source: .zero, finger: finger, board: board,
        position: Position())
    }
    #expect(draft.habits.guidance == .clear)
    let end = CGPoint(x: board.midX, y: board.minY + 270)
    draft.drop(at: end, board: board, to: model)
    #expect(draft.reminder == nil)
    #expect(try store.load().habits.guidance == .opening)
    let next = GameModel(store: store)
    next.play()
    let active = next.draft
    active.select(.monomino, in: Position())
    active.target(Cell(row: 8, column: 5), in: Position())
    #expect(active.reminder?.problem == .mustCoverStart)
    active.target(Player.blue.start, in: Position())
    #expect(active.reminder == nil)
    #expect(try store.load().habits.guidance == .clear)
  }

  #if DEBUG
    @Test(arguments: [RuleViolation.sharesEdge, .missingCorner, .overlap])
    func tappedAndInspectedMistakesShareOneShortReminderWithVoiceOver(_ problem: RuleViolation)
      throws
    {
      let match = try #require(try Scenario.midgame.state().match)
      let board = match.board
      let draft = PlacementModel()
      let target = try #require(
        (0..<400).lazy.map {
          Move(
            orientation: Piece.monomino.initialOrientation,
            origin: Cell(row: $0 / 20, column: $0 % 20))
        }.first {
          board.violation(for: $0, as: .blue) == problem
            && board.assistedMove(near: $0, for: .blue) == nil
        })
      draft.select(.monomino, in: board)
      draft.target(target.origin, in: board)
      #expect(draft.reminder == nil)
      #expect(match.describe(target, candidate: nil).contains(Words.invalid))
      #expect(draft.inspect(target.origin, in: board))
      let first = try #require(draft.reminder)
      #expect(first.problem == problem)
      #expect(
        match.describe(target, candidate: nil, reminder: first.problem).contains(
          Words.reason(problem)))
      draft.target(target.origin, in: board)
      draft.dismissReminder(first)
      let fresh = try #require(draft.reminder)
      draft.dismissReminder(fresh)
      #expect(draft.reminder == nil)
      draft.target(target.origin, in: board)
      #expect(draft.reminder != nil)
      let valid = try #require(match.options[.monomino].first)
      draft.target(valid.origin, in: board)
      #expect(draft.reminder == nil)
      #expect(draft.habits.guidance == .clear)
    }
  #endif
}
