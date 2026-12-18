import KadoRules
import Synchronization
import Testing

@testable import KadoAI

struct ThinkingTests {
  @Test func observingEveryLevelPreservesItsSeededDecisionAndOnlyShowsLegalCandidates() async throws
  {
    var position = Position()
    for ply in 0..<51 {
      let legal = position.legalMoves()
      try position.play(legal[(ply * 71 + 5) % legal.count])
    }
    for level in Level.allCases {
      let opponent = Opponent(level: level)
      let seed = UInt64(190 + level.rawValue)
      let expected = try #require(try await opponent.chooseMove(in: position, seed: seed))
      if level.usesTerritory {
        let fallback = Opponent(level: min(level, .strongestSearch))
        let completed = try await fallback.teachingMove(in: position, seed: seed)
        #expect(expected == completed, "Interrupted before completing level \(level.rawValue)")
      }
      var progress = 0.0
      var snapshots = 0
      var decisions = 0
      for try await event in opponent.thinking(in: position, seed: seed) {
        #expect(event.progress >= progress)
        #expect((0...1).contains(event.progress))
        progress = event.progress
        #expect(decisions == 0)
        switch event {
        case .snapshot(let report):
          snapshots += 1
          let leaders = report.candidates
          try #require((1...3).contains(leaders.count))
          #expect(Set(leaders.map(\.move)).count == leaders.count)
          #expect(leaders.allSatisfy { position.isLegal($0.move) })
          #expect(leaders.first?.strength == 1)
          #expect(leaders.map(\.strength) == leaders.map(\.strength).sorted(by: >))
          #expect(leaders.allSatisfy { (0...1).contains($0.strength) })
        case .decision(let move):
          decisions += 1
          #expect(move == expected, "Level \(level.rawValue)")
        }
      }
      #expect(snapshots > 0)
      #expect(decisions == 1)
      #expect(progress == 1)
    }
  }

  @Test func aFastOneChoicePlayerRetainsItsThreeBestEvaluatedMoves() async throws {
    let position = Position()
    let level = try #require(Level(rawValue: 12))
    let opponent = Opponent(level: level)
    let seed: UInt64 = 1024
    let expected = try await opponent.chooseMove(in: position, seed: seed)
    var stream = opponent.thinking(in: position, seed: seed).makeAsyncIterator()
    guard case .snapshot(let snapshot) = try await stream.next() else {
      Issue.record("The replay snapshot is missing")
      return
    }
    #expect(snapshot.candidates.count == 3)
    #expect(snapshot.candidates.first?.move == expected)
    #expect(snapshot.progress == 1)
    #expect(try await stream.next() == .decision(expected))
    #expect(try await stream.next() == nil)
  }

  @Test func cancellingBeforeTheFirstElementDoesNotStartASearch() async {
    let stream = Opponent(level: .strongest).thinking(in: Position(), seed: 19)
    let task = Task {
      var iterator = stream.makeAsyncIterator()
      withUnsafeCurrentTask { $0?.cancel() }
      return try await iterator.next()
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func cancellingAfterAFastPreviewNeverAppliesTheBufferedDecision() async {
    let task = Task {
      let opponent = Opponent(level: .weakest)
      var stream = opponent.thinking(in: Position(), seed: 481).makeAsyncIterator()
      guard case .snapshot = try await stream.next() else {
        Issue.record("Missing candidate preview")
        return
      }
      withUnsafeCurrentTask { $0?.cancel() }
      _ = try await stream.next()
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func aFinishedGameOnlyReportsTheAbsenceOfAMove() async throws {
    var position = Position()
    while let move = position.legalMoves().first { try position.play(move) }
    var stream = Opponent(level: .strongest).thinking(in: position, seed: 22).makeAsyncIterator()
    #expect(try await stream.next() == .decision(nil))
    #expect(try await stream.next() == nil)
  }

  @Test func aSlowSubscriberSkipsBackloggedPreviewsAndReceivesTheDecisionImmediately() throws {
    let move = try #require(Position().legalMoves().first)
    let first = ThinkingCandidate(move: move, strength: 1)
    let preview = ThinkingEvent.snapshot(ThinkingSnapshot(candidates: [first], progress: 0.5))
    var delivery = ThinkingDelivery()
    let start = ContinuousClock.now
    let visible = [0, 370, 371, 469, 470].map {
      delivery.accepts(preview, at: start + .milliseconds($0))
    }
    let final = delivery.accepts(.decision(move), at: start + .milliseconds(470))
    #expect(visible == [true, true, false, false, true])
    #expect(final)
  }

  @Test func burstsAreCoalescedWithoutDroppingTheDecision() throws {
    let events = Mutex<[ThinkingEvent]>([])
    let placements = Position().placements()
    let reports = ThinkingReports(start: .now - .seconds(1)) { event in
      events.withLock { $0.append(event) }
    }
    reports.budget(500)
    let leader = placements[3].move
    reports.scored(leader, value: 7)
    for index in 0..<30 { reports.scored(placements[index].move, value: 0) }
    reports.finish(leader)
    let results = events.withLock { $0 }
    #expect(results.count == 2)
    #expect(results.first?.progress == 1.0 / 500)
    #expect(results.last == .decision(leader))
  }
}
