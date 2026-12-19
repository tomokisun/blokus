import Foundation
import Testing

@testable import Kado

@MainActor
struct ArchiveWriterTests {
  private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private var file: URL { directory.appending(path: "session.json") }

  @Test func theNewestSnapshotIncludesEveryEarlierChangeWhenLoadedOrInspected() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ArchiveStore(file: file)
    var snapshot = Archive()
    for _ in 0..<19 {
      snapshot.habits.tempo.record(.seconds(3))
      snapshot.habits.hand.record(.left)
      snapshot.habits.guidance = .corner
      store.enqueue(snapshot) { Issue.record("A queued write failed") }
    }
    guard case .ready(let loaded) = store.inspect() else {
      Issue.record("The last queued save should be readable")
      return
    }
    #expect(loaded.habits == snapshot.habits)
    snapshot.habits.guidance = .clear
    store.enqueue(snapshot) { Issue.record("The latest write failed") }
    #expect(try store.load().habits == snapshot.habits)
  }

  @Test func aSynchronousResetIsDurableAndCannotBeOverwrittenByAnOlderWrite() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ArchiveStore(file: file)
    var old = Archive()
    old.habits.tempo.hurry()
    for _ in 0..<12 {
      store.enqueue(old) { Issue.record("Saving before reset failed") }
    }
    try store.save(Archive())
    store.waitForWrites()
    let onDisk = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
    #expect(onDisk.habits == PlayerHabits())
  }
}
