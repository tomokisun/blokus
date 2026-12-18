import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct DecisionTests {
  @Test func onlySuccessfulBlueMovesQueueThePositionBeforeTheyWerePlayed() throws {
    var match = Match(table: PlayerProfile().nextTable, seed: 0)
    let bad = Move(orientation: Piece.monomino.initialOrientation, origin: Player.red.start)
    #expect(throws: RuleViolation.mustCoverStart) { try match.play(bad) }
    #expect(match.decisions.pending.isEmpty)
    let before = match.position
    let first = try #require(before.legalMoves().last)
    try match.play(first)
    try match.play(try #require(match.position.legalMoves().first))
    let decision = try #require(match.decisions.pending.first)
    #expect(decision.move == first)
    #expect(decision.before == before)
    #expect(decision.index == 0)
    #expect(match.decisions.pending.count == 1)
  }

  @Test func replayRestoresFinishedExpiredAndPendingDecisionsWithoutDoubleCounting() async throws {
    var match = Match(table: PlayerProfile().nextTable, seed: 7)
    for _ in 0..<9 { try match.play(try #require(match.position.legalMoves().first)) }
    let pending = match.decisions.pending
    try #require(pending.count == 3)
    let item = pending[0]
    let score = try await MoveAnalysis.analyze(item.move, in: item.before, until: nil)
    match.resolveDecision(0, analysis: score)
    match.resolveDecision(0, analysis: score)
    match.resolveDecision(1, analysis: nil)
    let encoded = try JSONEncoder().encode(match)
    let copy = try JSONDecoder().decode(Match.self, from: encoded)
    #expect(copy.decisions.completed == [score])
    #expect(copy.decisions.expired == [1])
    #expect(copy.decisions.pending.map(\.index) == [2])
    #expect(copy.decisions.pending.first?.before == pending[2].before)
    var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    object["analyses"] = "unreadable"
    let malformed = try JSONSerialization.data(withJSONObject: object)
    let repaired = try JSONDecoder().decode(Match.self, from: malformed)
    #expect(repaired.position == match.position)
    #expect(repaired.decisions.completed.isEmpty)
    #expect(repaired.decisions.pending.map(\.index) == [0, 2])
    object["analyserID"] = "previous"
    let stale = try JSONSerialization.data(withJSONObject: object)
    let migrated = try JSONDecoder().decode(Match.self, from: stale)
    #expect(migrated.decisions.pending.map(\.index) == [0, 1, 2])
  }
}
