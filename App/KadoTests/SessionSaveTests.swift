import Foundation
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct SessionSaveTests {
  private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private var file: URL { directory.appending(path: "session.json") }

  private func playing(_ store: ArchiveStore) -> GameModel {
    let game = Match(table: PlayerProfile().nextTable, seed: 418)
    let model = GameModel(store: store, archive: Archive(match: game))
    model.play()
    return model
  }

  private func deliverEnqueuedFailures() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
  }

  @Test func leavingImmediatelyAfterPlacementFlushesTheBoardAndTheLearnedState() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = playing(ArchiveStore(file: file))
    let move = try #require(Position().legalMoves().first { $0.piece == .l5 })
    let before = model.draft.habits
    try #require(model.place(move))
    model.setActive(false)
    let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
    #expect(archive.match?.game.record.moves == [move])
    #expect(archive.habits != before)
    #expect(archive.habits == model.draft.habits)
  }

  @Test func aFailedPlacementSavePausesTheGameUntilRetryPersistsThatSamePosition() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ArchiveStore(file: file)
    try Data().write(to: directory)
    let model = playing(store)
    let move = try #require(Position().legalMoves().first)
    try #require(model.place(move))
    model.setMenu(true)
    store.waitForWrites()
    await deliverEnqueuedFailures()
    #expect(model.failure == .save)
    model.retry()
    #expect(model.failure == .save)
    try FileManager.default.removeItem(at: directory)
    model.retry()
    #expect(model.failure == nil)
    #expect(try store.load().match?.game.record.moves == [move])
    #expect(model.match?.game.record.moves == [move])
  }

  @Test func aPreviouslyFailedWriteCannotInterruptASuccessfulReset() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ArchiveStore(file: file)
    try Data().write(to: directory)
    let model = playing(store)
    try #require(model.place(try #require(Position().legalMoves().first)))
    model.setActive(false)
    try FileManager.default.removeItem(at: directory)
    model.resetProgress()
    await deliverEnqueuedFailures()
    #expect(model.failure == nil)
    #expect(model.page == .home)
    let reset = try store.load()
    #expect(reset.match == nil)
    #expect(reset.habits == PlayerHabits())
  }
}
