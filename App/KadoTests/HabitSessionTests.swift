import Foundation
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct HabitSessionTests {
  @Test func oneHurryPerRoundPersistsImmediatelyAndOnlyHumanMovesTeachPersonalTempo() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ArchiveStore(file: folder.appending(path: "session.json"))
    let model = GameModel(store: store, paced: false) { position, _, _ in
      position.legalMoves().first
    }
    model.play()
    model.hurry()
    #expect(model.draft.habits.tempo == PlayingTempo())
    try #require(model.place(try #require(Position().legalMoves().first)))
    let afterMove = try store.load().habits.tempo
    #expect(afterMove.interval(for: .normal) < ComputerSpeed.normal.interval)
    var expected = afterMove
    expected.hurry()
    model.hurry()
    model.hurry()
    #expect(try store.load().habits.tempo == expected)
    await model.waitForTurns()
    #expect(model.humanTurn)
    #expect(model.draft.habits.tempo == expected)
    model.home()
    let restored = GameModel(store: store)
    #expect(restored.draft.habits.tempo == expected)
    restored.preferences.speed = .fast
    #expect(restored.draft.habits.tempo.interval(for: .fast) < ComputerSpeed.fast.interval)
  }

  @Test func dragSamplesVoteOncePerDropAndControlsStayStillUntilTheNextSelection() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ArchiveStore(file: folder.appending(path: "session.json"))
    let model = GameModel(store: store)
    model.play()
    let draft = model.draft
    let board = CGRect(x: 10, y: 70, width: 360, height: 360)
    let origin = CGPoint(x: 42, y: 480)
    let finger = CGPoint(x: board.midX, y: board.midY)
    for _ in 0..<5 {
      for _ in 0..<12 {
        draft.drag(
          facing: Piece.domino.initialOrientation, source: origin, finger: finger,
          board: board, position: Position(), thumb: .left)
      }
      #expect(draft.controlSide == .right)
      #expect(draft.habits.hand.side == .right)
      draft.drop(at: finger, board: board, to: model)
      #expect(draft.controlSide == .right)
      draft.returned()
    }
    #expect(try store.load().habits.hand.side == .left)
    draft.select(.v3, in: Position())
    #expect(draft.controlSide == .left)
    let resumed = GameModel(store: store)
    #expect(resumed.draft.controlSide == .left)
    #expect(resumed.match?.history.isEmpty == true)
  }

  @Test func oneRejectedGestureCoalescesItsGripAndReminderIntoOneSave() {
    let model = GameModel(store: .temporary)
    model.play()
    let draft = model.draft
    var changes = [PlayerHabits]()
    draft.saveHabits = { [weak draft] in
      if let draft { changes.append(draft.habits) }
    }
    let board = CGRect(x: 10, y: 70, width: 360, height: 360)
    let point = CGPoint(x: board.midX, y: board.midY)
    draft.drag(
      facing: Piece.domino.initialOrientation, source: .zero, finger: point,
      board: board, position: Position(), thumb: .left)
    draft.drop(at: point, board: board, to: model)
    #expect(changes == [draft.habits])
    #expect(changes.first?.guidance == .opening)
    #expect(changes.first?.hand != HandPreference())
  }

  @Test(arguments: Player.allCases)
  func onlyAConfirmedHumanPlacementCountsAndTheFacingIsRememberedAsSeenFromEverySeat(_ seat: Player)
    throws
  {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ArchiveStore(file: folder.appending(path: "session.json"))
    let table = PlayerProfile().nextTable.assigning(Seating(human: seat))
    var match = Match(table: table, seed: 17)
    while !match.isHumanTurn { try match.play(try #require(match.position.legalMoves().last)) }
    let move = try #require(
      match.options[.l4].first { $0.orientation != Piece.l4.initialOrientation })
    var habits = PlayerHabits()
    habits.orientations.record(move.orientation)
    habits.orientations.record(move.orientation)
    try store.save(Archive(match: match, habits: habits))
    let model = GameModel(store: store)
    model.play()
    let draft = model.draft
    draft.select(.l4, in: match.board)
    draft.rotate(in: match.board)
    draft.show(move, in: match.board)
    draft.cancel()
    #expect(!model.place(Move(orientation: move.orientation, origin: Cell(row: 6, column: 6))))
    #expect(draft.habits == habits)
    #expect(model.place(move))
    #expect(!model.place(move))
    model.home()
    habits.orientations.record(move.orientation)
    let saved = try store.load()
    #expect(saved.habits.orientations == habits.orientations)
    let next = PlacementModel(human: .green, habits: saved.habits)
    #expect(next.trayFacing(.l4) == move.orientation)
    next.select(.l4, in: Position().viewed(from: BoardPerspective(.green)))
    #expect(next.selected == move.orientation)
    next.flip(in: match.board)
    #expect(next.trayFacing(.l4) == move.orientation.flippedHorizontally())
    next.cancel()
    #expect(next.trayFacing(.l4) == move.orientation)
  }
}
