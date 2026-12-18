import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Observation
import Synchronization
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
    match.resolveDecision(0, result: .success(score))
    match.resolveDecision(0, result: .success(score))
    match.resolveDecision(1, result: .failure(.timeout))
    let encoded = try JSONEncoder().encode(match)
    let copy = try JSONDecoder().decode(Match.self, from: encoded)
    #expect(copy.decisions.completed == [score])
    #expect(copy.decisions.failures == [1: .timeout])
    #expect(copy.decisions.pending.map(\.index) == [2])
    #expect(copy.decisions.pending.first?.before == pending[2].before)
    var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var legacy = object
    legacy["analysisFailures"] = nil
    legacy["expired"] = [1]
    let old = try JSONDecoder().decode(
      Match.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(old.decisions.failures == [1: .legacyUnknown])
    #expect(old.decisions.hasTimeouts == false)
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

  @Test func analysisOverlapsComputerTurnsAndHomeCancelsWorkWithoutDiscardingTheInput() async throws
  {
    let (observations, report) = AsyncStream<Position>.makeStream()
    let (cancellations, cancelled) = AsyncStream<Bool>.makeStream()
    let slow = MoveAnalyser(identifier: GamePerformance.analyserID) { decision in
      report.yield(decision.position)
      do { try await Task.sleep(for: .seconds(4)) } catch {
        cancelled.yield(Task.isCancelled)
        throw error
      }
      return MoveEvaluation(values: decision.legalMoves.indices.map(Double.init))
    }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ArchiveStore(file: folder.appending(path: "match.json"))
    let model = GameModel(store: store, paced: false, analyser: slow) { position, _, _ in
      position.legalMoves().first
    }
    model.play()
    let initial = Position()
    let move = try #require(initial.legalMoves().first)
    try #require(model.place(move))
    var inputs = observations.makeAsyncIterator()
    #expect(await inputs.next() == initial)
    await model.waitForTurns()
    #expect(model.match?.history.count == 4)
    #expect(model.match?.decisions.pending.count == 1)
    model.home()
    var stops = cancellations.makeAsyncIterator()
    #expect(await stops.next() == true)
    let restored = GameModel(store: store, paced: false)
    restored.play()
    try await waitUntilResolved(restored)
    let decisions = try #require(restored.match?.decisions)
    #expect(decisions.completed.first?.move == move)
    #expect(try store.load().match?.decisions.completed == decisions.completed)
  }

  @Test func resolvingSavedEvidenceLeavesBoardObserversIdleUntilTheNextMove() async throws {
    var match = Match(table: PlayerProfile().nextTable, seed: 903)
    for _ in 0..<4 { try match.play(try #require(match.position.legalMoves().first)) }
    let expired = MoveAnalyser(identifier: GamePerformance.analyserID) { _ in
      throw MoveAnalysis.AnalysisError.deadlineExceeded
    }
    let model = GameModel(store: .temporary, archive: Archive(match: match), analyser: expired)
    model.play()
    defer { model.home() }
    let changed = Mutex(false)
    let position = try #require(
      withObservationTracking {
        model.match?.position
      } onChange: {
        changed.withLock { $0 = true }
      })
    try await waitUntilResolved(model)
    #expect(model.match?.decisions.failures == [0: .timeout])
    #expect(!changed.withLock { $0 })
    try #require(model.place(try #require(position.legalMoves().first)))
    #expect(changed.withLock { $0 })
  }

  @Test func aTimeoutStaysDeferredWhileTheGameIsPlayable() async throws {
    let expired = MoveAnalyser(identifier: GamePerformance.analyserID) { _ in
      throw MoveAnalysis.AnalysisError.deadlineExceeded
    }
    let model = GameModel(store: .temporary, paced: false, analyser: expired) { position, _, _ in
      position.legalMoves().first
    }
    model.play()
    try #require(model.place(try #require(Position().legalMoves().last)))
    await model.waitForTurns()
    try await waitUntilResolved(model)
    #expect(model.match?.decisions.failures == [0: .timeout])
    #expect(model.match?.decisions.completed.isEmpty == true)
    #expect(model.failure == nil)
    #expect(model.humanTurn)
  }

  @Test func aKillDuringTheLastBeatSettlesExactlyOnceUsingSavedEvidence() async throws {
    #if DEBUG
      let sample = try #require(try RecordedGame.library().first)
      var match = Match(table: PlayerProfile().nextTable, seed: sample.seed)
      for move in sample.record.moves { try match.play(move) }
      let first = try #require(match.decisions.pending.first)
      let analysis = try await MoveAnalysis.analyze(first.move, in: first.before, until: nil)
      let second = match.decisions.pending[1]
      let retried = try await MoveAnalysis.analyze(second.move, in: second.before, until: nil)
      match.resolveDecision(0, result: .success(analysis))
      match.resolveDecision(1, result: .failure(.timeout))
      for decision in match.decisions.pending {
        match.resolveDecision(decision.index, result: .failure(.analysisError))
      }
      let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: folder) }
      let store = ArchiveStore(file: folder.appending(path: "session.json"))
      try store.save(Archive(match: match))
      let model = GameModel(store: store, paced: false)
      model.play()
      await model.waitForTurns()
      var expected = PlayerProfile()
      expected.finish(
        try #require(match.position.finalScores), against: match.table,
        analyses: [analysis, retried])
      #expect(model.match?.decisions.recoveredTimeouts == [1])
      #expect(try store.load().match?.decisions.completed == [analysis, retried])
      #expect(model.profile == expected)
      #expect(GameModel(store: store).profile == expected)
      #expect(model.profile.measuringProgress == 1)
    #endif
  }

  @Test func aResignationResumesTimeoutRecoveryBeforeCountingItsEighthDecision() async throws {
    #if DEBUG
      let sample = try #require(try RecordedGame.library().first)
      var match = Match(table: PlayerProfile().nextTable, seed: sample.seed)
      for move in sample.record.moves.prefix(32) { try match.play(move) }
      let decisions = match.decisions.pending
      try #require(decisions.count == 8)
      for decision in decisions.prefix(7) {
        match.resolveDecision(
          decision.index,
          result: try await decision.evaluate(using: .reference, until: .now + .seconds(3)))
      }
      match.resolveDecision(7, result: .failure(.timeout))
      let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: folder) }
      let store = ArchiveStore(file: folder.appending(path: "session.json"))
      let model = GameModel(store: store, archive: Archive(match: match), paced: false)
      model.play()
      try #require(model.humanTurn)
      model.resign()
      #expect(model.humanTurn == false)
      model.setActive(false)
      #expect(try store.load().match?.resignationRequested == true)
      let resumed = GameModel(store: store, paced: false)
      resumed.play()
      await resumed.waitForTurns()
      #expect(resumed.match?.finish?.resigned == true)
      #expect(resumed.match?.decisions.recoveredTimeouts == [7])
      #expect(resumed.match?.decisions.completed.count == 8)
      #expect(resumed.profile.placements.fourth == 1)
      #expect(resumed.profile.measuringProgress == 1)
      #expect(try store.load().profile == resumed.profile)
      #expect(try store.load().match?.resignationRequested == false)
    #endif
  }

  private func waitUntilResolved(_ model: GameModel) async throws {
    for _ in 0..<100 {
      if model.match?.decisions.pending.isEmpty == true { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Analysis never resolved")
  }
}
