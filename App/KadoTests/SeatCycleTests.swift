import Foundation
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct SeatCycleTests {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private var store: ArchiveStore { ArchiveStore(file: folder.appending(path: "session.json")) }

  @Test func startingAGameDealsOnceEvenAfterSeveralResumesAndResetRestoresBlue() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var colours = [Player]()
    for count in 0..<9 {
      let session = GameModel(store: store, paced: false)
      let shown = session.homeTable
      if count == 0 { #expect(shown.human == .blue) }
      session.play()
      let recorded = try #require(session.match)
      #expect(recorded.table == shown)
      let planned = session.nextTable
      #expect(planned.human != shown.human)
      colours.append(recorded.human)
      session.home()
      let recovery = GameModel(store: store, paced: false)
      #expect(recovery.homeTable == shown)
      #expect(recovery.nextTable == planned)
      recovery.play()
      await recovery.waitForTurns()
      #expect(recovery.humanTurn)
      #expect(recovery.match?.history.count == shown.human.rawValue)
      #expect(recovery.nextTable == planned)
      recovery.resign()
      #expect(recovery.profile.lastChange?.human == shown.human)
      let result = GameModel(store: store)
      #expect(result.nextTable == recovery.nextTable)
      #expect(result.nextTable.seating == planned.seating)
      result.home()
    }
    #expect(Set(colours[1...4]) == Set(Player.allCases))
    #expect(Set(colours[5...8]) == Set(Player.allCases))
    let reset = GameModel(store: store)
    reset.resetProgress()
    let new = GameModel(store: store)
    #expect(new.nextTable.human == .blue)
    #expect(new.nextTable == reset.nextTable)
    let saved = try store.load()
    #expect(new.nextTable == PlayerProfile().nextTable.assigning(saved.seatCycle.next))
  }

  @Test func repairingOnlyTheDeckKeepsTheCurrentPlayerRecordAndSettings() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var profile = PlayerProfile()
    let table = profile.nextTable.assigning(Seating(human: .yellow))
    profile.resign(against: table)
    var match = Match(table: table, seed: 789)
    try match.play(try #require(Position().legalMoves().first))
    let prefs = Preferences(speed: .fast, haptics: false)
    try store.save(Archive(profile: profile, preferences: prefs, match: match))
    let file = try #require(store.file)
    var json = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    var cycle = try #require(json["seatCycle"] as? [String: Any])
    cycle["remaining"] = [2, 2]
    json["seatCycle"] = cycle
    try JSONSerialization.data(withJSONObject: json).write(to: file)
    let model = GameModel(store: store)
    #expect(model.recovery?.damaged == [.seatCycle])
    model.repairSave()
    #expect(model.failure == nil)
    let restored = try store.load()
    #expect(restored.profile == profile)
    #expect(restored.preferences == prefs)
    #expect(restored.match?.human == .yellow)
    #expect(restored.match?.game == match.game)
    #expect(restored.seatCycle.next.human == .blue)
    #expect(restored.seatCycle.next == model.nextTable.seating)
  }

  @Test func oldSessionsRestoreBlueAndAColourMismatchUsesMatchRecovery() throws {
    let old = Data(
      #"{"profile":{"rating":980,"placements":{"first":0,"second":0,"third":0,"fourth":0},"consecutiveFourths":0},"preferences":{"speed":"normal","haptics":true,"hints":true},"match":{"seed":30,"table":{"yellow":1,"red":2,"green":1},"record":{"setup":"fourCorners","moves":[]}}}"#
        .utf8)
    let legacy = try JSONDecoder().decode(Archive.self, from: old)
    #expect(legacy.match?.human == .blue)
    #expect(legacy.match?.table.rivalSeat == .red)
    #expect(legacy.seatCycle.next.human == .blue)
    var object = try #require(try JSONSerialization.jsonObject(with: old) as? [String: Any])
    var match = try #require(object["match"] as? [String: Any])
    match["record"] = ["setup": "fourCorners", "human": 1, "moves": []]
    object["match"] = match
    #expect(
      Recovery(original: try JSONSerialization.data(withJSONObject: object)).damaged == [.match])
  }
}
