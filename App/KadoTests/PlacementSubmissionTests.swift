import CoreGraphics
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct PlacementSubmissionTests {
  private func opening() -> GameModel {
    let session = GameModel(store: .temporary, seed: 108)
    session.play()
    let draft = session.draft
    draft.select(.monomino, in: Position())
    draft.target(Player.blue.start, in: Position())
    return session
  }

  @Test func aSecondTapCannotQueueASecondPlacement() async throws {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    let move = try #require(draft.preview)
    let first = try #require(draft.submit(.confirm(side: 360), to: session))
    #expect(draft.submit(.confirm(side: 360), to: session) == nil)
    #expect(session.match?.history.isEmpty == true)
    #expect(draft.departingPiece == move.piece)
    #expect(draft.preview == move)
    #expect(session.match?.humanState.inventory.contains(move.piece) == true)
    #expect(draft.habits == PlayerHabits())
    await first.value
    #expect(draft.departingPiece == nil)
    #expect(session.match?.game.record.moves == [move])
    #expect(draft.preview == nil)
  }

  @Test func cancelingAConfirmationRestoresTheSlotWithoutChangingInventoryOrMemory() async throws {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    let preview = try #require(draft.preview)
    let pending = try #require(draft.submit(.confirm(side: 360), to: session))
    #expect(draft.departingPiece == preview.piece)
    pending.cancel()
    await pending.value
    #expect(draft.departingPiece == nil)
    #expect(draft.preview == preview)
    #expect(session.match?.humanState.inventory.contains(preview.piece) == true)
    #expect(draft.habits == PlayerHabits())
  }

  @Test func anIllegalConfirmationKeepsTheOriginalSlotAndThePreview() async throws {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    draft.step(.right)
    let move = try #require(draft.preview)
    let pending = try #require(draft.submit(.confirm(side: 360), to: session))
    #expect(draft.departingPiece == nil)
    await pending.value
    #expect(draft.departingPiece == nil)
    #expect(draft.preview == move)
    #expect(session.match?.history.isEmpty == true)
  }

  @Test func cancelingAScheduledTapAllowsAReplacementWithoutLosingTheTarget() async throws {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    let first = try #require(draft.submit(.confirm(side: 360), to: session))
    first.cancel()
    let replacement = try #require(draft.submit(.confirm(side: 360), to: session))
    await first.value
    await replacement.value
    #expect(session.match?.history.count == 1)
  }

  @Test func canceledOrMovedPreviewsNeverCommitInTheNextUpdate() async throws {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    let moved = try #require(draft.submit(.confirm(side: 360), to: session))
    draft.step(.right)
    await moved.value
    #expect(session.match?.history.isEmpty == true)
    draft.step(.left)
    let canceled = try #require(draft.submit(.confirm(side: 360), to: session))
    draft.cancel()
    await canceled.value
    #expect(session.match?.history.isEmpty == true)
  }

  @Test func leavingBeforeAnImpactCancelsTheReleasedLiftEvenIfTheMatchResumes() async throws {
    let session = opening()
    let draft = session.draft
    let board = CGRect(x: 0, y: 0, width: 360, height: 360)
    let target = CGPoint(x: 9, y: 351)
    draft.drag(
      facing: Piece.monomino.initialOrientation, source: .zero, finger: target, board: board,
      position: Position())
    let release = try #require(draft.submit(.drop(at: target, board: board), to: session))
    session.home()
    session.play()
    await release.value
    #expect(session.match?.history.isEmpty == true)
    #expect(draft.lift == nil)
    session.home()
  }

  @Test(arguments: [true, false])
  func anInterruptedConfirmationCannotLandAfterTheSameTurnReturns(_ menu: Bool) async throws {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    let target = try #require(draft.preview)
    let commit = try #require(draft.submit(.confirm(side: 360), to: session))
    if menu {
      session.setMenu(true)
      session.setMenu(false)
    } else {
      session.setActive(false)
      session.setActive(true)
    }
    await commit.value
    #expect(commit.isCancelled)
    #expect(draft.departingPiece == nil)
    #expect(session.match?.history.isEmpty == true)
    #expect(draft.preview == target)
    let next = try #require(draft.submit(.confirm(side: 360), to: session))
    await next.value
    #expect(session.match?.game.record.moves == [target])
  }

  @Test func aRejectedDropStartsItsReturnWithoutWaitingForAnotherFrame() {
    let session = opening()
    defer { session.home() }
    let draft = session.draft
    let board = CGRect(x: 0, y: 0, width: 360, height: 360)
    let target = CGPoint(x: 182, y: 224)
    draft.drag(
      facing: Piece.monomino.initialOrientation, source: .zero, finger: target, board: board,
      position: Position())
    #expect(draft.submit(.drop(at: target, board: board), to: session) == nil)
    #expect(draft.lift?.returning == true && draft.rejections == 1)
    #expect(session.match?.history.isEmpty == true)
  }

  @Test func aPlanIsReadyImmediatelyButCannotQueueConfirmation() async throws {
    let table = PlayerProfile().nextTable.assigning(Seating(human: .yellow))
    let session = GameModel(
      store: .temporary, archive: Archive(match: Match(table: table, seed: 37)))
    session.play()
    defer { session.home() }
    let draft = session.draft
    let board = CGRect(x: 0, y: 0, width: 360, height: 360)
    let target = CGPoint(x: 9, y: 351)
    draft.drag(
      facing: Piece.monomino.initialOrientation, source: .zero, finger: target, board: board,
      position: try #require(session.match).board)
    #expect(draft.submit(.drop(at: target, board: board), to: session) == nil)
    #expect(draft.preview != nil && draft.lift == nil)
    #expect(draft.departingPiece == nil)
    #expect(draft.submit(.confirm(side: 360), to: session) == nil)
    #expect(session.match?.history.isEmpty == true)
  }
}
