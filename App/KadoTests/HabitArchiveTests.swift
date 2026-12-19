import Foundation
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct HabitArchiveTests {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private var store: ArchiveStore { ArchiveStore(file: folder.appending(path: "session.json")) }

  private var sample: PlayerHabits {
    var memory = PlayerHabits()
    for _ in 0..<5 {
      memory.orientations.record(Piece.f5.initialOrientation.flippedHorizontally())
      memory.hand.record(.left)
      memory.tempo.hurry()
      let facing = Piece.v5.initialOrientation
      memory.lift.recordCorrection(
        from: Move(orientation: facing, origin: Cell(row: 10, column: 4)),
        to: Move(orientation: facing, origin: Cell(row: 9, column: 4)))
    }
    _ = memory.guidance.attempt(.sharesEdge)
    return memory
  }

  @Test func legacyArchivesStartNeutralAndSettingsSurviveAFullReset() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let preferences = Preferences(speed: .fast, haptics: .off, hints: false)
    let archive = Archive(preferences: preferences, habits: sample)
    let bytes = try JSONEncoder().encode(archive)
    var legacy = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    legacy["habits"] = nil
    let data = try JSONSerialization.data(withJSONObject: legacy)
    let migrated = try JSONDecoder().decode(Archive.self, from: data)
    #expect(migrated.habits == PlayerHabits())
    #expect(Recovery(original: data).damaged.isEmpty)
    try store.save(archive)
    let session = GameModel(store: store)
    session.play()
    #expect(session.draft.habits == sample)
    session.home()
    let restored = GameModel(store: store)
    #expect(restored.draft.habits == sample)
    restored.resetProgress()
    #expect(restored.draft.habits == PlayerHabits())
    let reset = try store.load()
    #expect(reset.habits == PlayerHabits())
    #expect(reset.preferences == preferences)
  }

  @Test(arguments: ["orientations", "hand", "lift", "tempo", "guidance"])
  func repairingOneBrokenLearnerRetainsThePositionAndEveryOtherPreference(_ name: String) throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var current = Match(table: PlayerProfile().nextTable, seed: 1729)
    try current.play(try #require(current.position.legalMoves().last))
    let archive = Archive(match: current, habits: sample)
    let bytes = try JSONEncoder().encode(archive)
    var contents = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    var habits = try #require(contents["habits"] as? [String: Any])
    habits[name] = NSNull()
    contents["habits"] = habits
    let bad = try JSONSerialization.data(withJSONObject: contents)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = try #require(store.file)
    try bad.write(to: file, options: .atomic)
    let session = GameModel(store: store)
    let issue = try #require(session.recovery)
    var expected = sample
    let part: Recovery.Part
    switch name {
    case "orientations":
      expected.orientations = .init()
      part = .orientations
    case "hand":
      expected.hand = .init()
      part = .hand
    case "lift":
      expected.lift = .init()
      part = .lift
    case "tempo":
      expected.tempo = .init()
      part = .tempo
    default:
      expected.guidance = .clear
      part = .guidance
    }
    #expect(issue.damaged == [part])
    #expect(session.failure == .load)
    #expect(try Data(contentsOf: file) == bad)
    session.repairSave()
    #expect(session.failure == nil)
    #expect(session.match?.game.record == current.game.record)
    #expect(session.draft.habits == expected)
    #expect(try store.load().habits == expected)
    let backup = folder.appending(path: "DamagedSaves/\(issue.backupID.uuidString).json")
    #expect(try Data(contentsOf: backup) == bad)
    session.resetProgress()
    #expect(!FileManager.default.fileExists(atPath: backup.path))
    #expect(try store.load().habits == PlayerHabits())
  }
}
