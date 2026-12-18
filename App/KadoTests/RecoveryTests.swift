import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

struct RecoveryTests {
  private let file = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(
    path: "session.json")
  private var store: ArchiveStore { ArchiveStore(file: file) }

  private func createSave() throws -> [String: Any] {
    var profile = PlayerProfile()
    let scores = Scores(blue: 20, yellow: -12, red: -5, green: -3)
    for _ in 0..<30 { profile.finish(scores, against: profile.nextTable) }
    var current = Match(table: profile.nextTable, seed: 123)
    try current.play(try #require(current.position.legalMoves().first))
    try store.save(
      Archive(
        profile: profile, preferences: Preferences(speed: .fast, haptics: false, hints: false),
        match: current))
    return try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
  }

  @Test func repeatedRetriesLeaveAnInvalidGameUntouchedUntilItIsBackedUpAndDiscarded() throws {
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var object = try createSave()
    let expected = try store.load()
    var match = try #require(object["match"] as? [String: Any])
    match["record"] = [
      "setup": "fourCorners",
      "moves": [
        [
          "orientation": ["piece": 0, "index": 0],
          "origin": ["row": 5, "column": 4],
        ]
      ],
    ]
    object["match"] = match
    let bytes = try JSONSerialization.data(withJSONObject: object)
    try bytes.write(to: file, options: .atomic)
    for _ in 0..<3 {
      guard case .damaged(let issue) = store.inspect() else {
        Issue.record("Expected an invalid game")
        return
      }
      #expect(issue.damaged == [.match])
      #expect(try Data(contentsOf: file) == bytes)
    }
    guard case .damaged(let problem) = store.inspect() else {
      throw CocoaError(.fileReadCorruptFile)
    }
    try store.repair(problem)
    let recovered = try store.load()
    #expect(recovered.profile == expected.profile)
    #expect(recovered.preferences == expected.preferences)
    #expect(recovered.match == nil)
    let folder = file.deletingLastPathComponent().appending(path: "DamagedSaves")
    let backup = folder.appending(path: problem.backupID.uuidString + ".json")
    #expect(try Data(contentsOf: backup) == bytes)
    try store.removeBackups()
    #expect(FileManager.default.fileExists(atPath: backup.path) == false)
  }

  @Test func corruptProfileAndPreferencesAreIndependentAndNeverOverwriteANewerSave() throws {
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var object = try createSave()
    var profile = try #require(object["profile"] as? [String: Any])
    profile["rating"] = 1e30
    object["profile"] = profile
    let invalid = Recovery(original: try JSONSerialization.data(withJSONObject: object))
    #expect(invalid.damaged == [.profile])
    #expect(invalid.readable.match?.history.count == 1)
    #expect(invalid.readable.preferences.speed == .fast)
    #expect(throws: CocoaError.self) { try store.repair(invalid) }
    #expect(try store.load().profile.gamesPlayed == 30)
    object["preferences"] = "broken"
    let both = Recovery(original: try JSONSerialization.data(withJSONObject: object))
    #expect(both.damaged == [.preferences, .profile])
    #expect(both.readable.match != nil)
  }

  @Test(arguments: [Int.max - 1, PlayerProfile.maximumGames])
  @MainActor func unsafeHistoryRecoversBeforeAnotherGameWithoutDiscardingItsMoves(_ total: Int)
    throws
  {
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var object = try createSave()
    var profile = try #require(object["profile"] as? [String: Any])
    profile["placements"] = ["first": 0, "second": 0, "third": 0, "fourth": total]
    profile["consecutiveFourths"] = total
    object["profile"] = profile
    let original = try JSONSerialization.data(withJSONObject: object)
    try original.write(to: file, options: .atomic)
    let session = GameModel(store: store)
    if total == PlayerProfile.maximumGames {
      #expect(session.failure == nil)
      session.play()
    }
    #expect(session.failure == .load)
    #expect(session.recovery?.damaged == [.profile])
    session.retry()
    #expect(session.failure == .load)
    #expect(try Data(contentsOf: file) == original)
    session.repairSave()
    #expect(session.failure == nil)
    #expect(session.profile == PlayerProfile())
    #expect(session.preferences.speed == .fast)
    #expect(session.match?.history.count == 1)
  }

  @Test func aDamagedReceiptDoesNotExposeAnUnsafeRatingDifference() throws {
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var object = try createSave()
    var match = try #require(object["match"] as? [String: Any])
    match["finish"] = ["previousRating": -1e30, "resigned": true]
    object["match"] = match
    let recovery = Recovery(original: try JSONSerialization.data(withJSONObject: object))
    #expect(recovery.damaged == [.match])
    #expect(recovery.readable.profile.gamesPlayed == 30)
  }
}
