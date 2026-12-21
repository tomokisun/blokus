import KadoAI
import KadoMatchmaking
import KadoRules
import Synchronization
import Testing

@testable import Kado

@MainActor
struct ThinkingFlowTests {
  @Test func allLevelsPublishLegalPreviewsAndKeepTheDecisionWithOrWithoutAnObserver() async throws {
    var position = Position()
    for _ in 0..<3 { try position.play(try #require(position.legalMoves().last)) }
    let input = position
    for level in Level.allCases {
      let seed = UInt64(317 + level.rawValue)
      var events = [ThinkingSnapshot]()
      let observed = try await ComputerEngine.choose(in: input, level: level, seed: seed) {
        events.append($0)
      }
      let silent = try await ComputerEngine.choose(in: input, level: level, seed: seed)
      let direct = try await Opponent(level: level).chooseMove(in: input, seed: seed)
      try #require(observed == silent && observed == direct)
      #expect(!events.isEmpty)
      #expect(input.isLegal(try #require(observed)))
      var last = 0.0
      for event in events {
        #expect((1...3).contains(event.candidates.count))
        #expect(event.candidates.allSatisfy { input.isLegal($0.move) })
        let layers = CandidateDisplay.visible(event, choice: nil)
        #expect(layers.map(\.move) == event.candidates.map(\.move))
        #expect(zip(layers, layers.dropFirst()).allSatisfy { $0.opacity > $1.opacity })
        #expect(layers.allSatisfy { $0.outlineProgress == nil })
        let extended = CandidateDisplay.visible(event, choice: nil, extended: true)
        #expect(extended.compactMap(\.outlineProgress) == [event.progress])
        let resolved = CandidateDisplay.visible(event, choice: observed, extended: true)
        #expect(resolved.first?.outlineProgress == nil)
        #expect(resolved.count == 1 && resolved.first?.move == observed)
        #expect(resolved.first?.resolving == true)
        #expect((last...1).contains(event.progress))
        last = event.progress
      }
    }
  }

  #if DEBUG
    @Test func skippingPresentationDoesNotRestartTheDecisionAlreadyInFlight() async throws {
      let saved = try Scenario.out.state()
      let current = try #require(saved.match)
      let startSeed = current.moveSeed
      let began = AsyncStream<Void>.makeStream()
      let finish = AsyncStream<Void>.makeStream()
      let attempts = Mutex(0)
      let model = GameModel(store: .temporary, archive: saved) { position, _, seed in
        if seed == startSeed {
          attempts.withLock { $0 += 1 }
          began.continuation.yield(())
          for await _ in finish.stream { break }
          try Task.checkCancellation()
        }
        return position.legalMoves().first
      }
      model.play()
      try #require(model.humanOut && model.thinking != nil)
      var starts = began.stream.makeAsyncIterator()
      await starts.next()
      model.skipToResult()
      finish.continuation.finish()
      await model.waitForTurns()
      #expect(model.page == .result)
      #expect(attempts.withLock { $0 } == 1)
    }
  #endif

  @Test func reportsAreRotatedToThePlayersViewAndCancelWhenTheGameCloses() async throws {
    let table = PlayerProfile().nextTable.assigning(Seating(human: .green))
    let session = GameModel(
      store: .temporary, archive: Archive(match: Match(table: table, seed: 731)))
    session.play()
    let end = ContinuousClock.now + .seconds(2)
    while session.thinkingSnapshot == nil, ContinuousClock.now < end {
      try await Task.sleep(for: .milliseconds(10))
    }
    let match = try #require(session.match)
    let thoughts = try #require(session.thinkingSnapshot)
    #expect(session.thinking == .blue)
    #expect(match.history.isEmpty)
    #expect(!thoughts.candidates.isEmpty)
    for candidate in thoughts.candidates {
      #expect(match.board.isLegal(candidate.move))
      #expect(candidate.move.cells.contains(match.perspective.screen(Player.blue.start)))
    }
    session.home()
    await session.waitForTurns()
    #expect(session.thinkingSnapshot == nil)
    #expect(session.match?.history.isEmpty == true)
  }
}

#if DEBUG
  extension ThinkingFlowTests {
    @Test(.serialized, arguments: [false, true])
    func bothTablesReproduceAllThreeLevelThirtyOpeningsFromTheSameSeed(practice: Bool)
      async throws
    {
      let seed: UInt64 = 4_256_496_035_105_980_893
      let model = GameModel(store: .temporary, seed: seed, paced: false)
      model.forcedHuman = .green
      if practice {
        model.openPractice()
        let setup = try #require(model.practiceSetup)
        setup.choose(.strongest)
        model.startPractice(setup)
      } else {
        model.tableOverride = .longThinkTable
        model.play()
      }
      #expect(model.match?.isPractice == practice)
      await model.waitForTurns()
      #expect(model.failure == nil)
      #expect(model.humanTurn)
      let record = try #require(model.match?.game.record)
      #expect(
        record.moves == [
          Move(orientation: Piece.w5.orientations[1], origin: Cell(row: 17, column: 0)),
          Move(orientation: Piece.w5.orientations[2], origin: Cell(row: 0, column: 0)),
          Move(orientation: Piece.z5.orientations[2], origin: Cell(row: 0, column: 17)),
        ])
    }

    @Test(arguments: [true, false])
    func leavingDuringAnExtendedTurnCancelsItsWorkAndRestartsAtTheSameSeed(
      background: Bool
    ) async throws {
      let table = ComputerTable.longThinkTable.assigning(Seating(human: .yellow))
      let archive = Archive(match: Match(table: table, seed: 417))
      let expected: UInt64 = 4_159_252_633_869_328_302
      let stream = AsyncStream<UInt64>.makeStream()
      let calls = Mutex(0)
      let model = GameModel(store: .temporary, archive: archive, paced: false) {
        board, level, seed in
        let attempt = calls.withLock { count in
          count += 1
          return count
        }
        #expect(level.rawValue == 30)
        #expect(seed == expected)
        stream.continuation.yield(seed)
        if attempt == 1 {
          try await withTaskCancellationHandler {
            try await Task.sleep(for: .seconds(5))
          } onCancel: {
            stream.continuation.yield(0)
          }
        }
        return board.legalMoves().first
      }
      let timeout = Task {
        try await Task.sleep(for: .seconds(3))
        stream.continuation.finish()
      }
      defer {
        timeout.cancel()
        stream.continuation.finish()
      }
      var events = stream.stream.makeAsyncIterator()
      model.play()
      try #require(await events.next() == expected)
      if background { model.setActive(false) } else { model.home() }
      try #require(await events.next() == 0)
      #expect(model.match?.history.isEmpty == true)
      #expect(model.thinking == nil)
      #expect(model.thinkingSnapshot == nil)
      if background { model.setActive(true) } else { model.play() }
      try #require(await events.next() == expected)
      await model.waitForTurns()
      #expect(model.match?.history.map(\.player) == [.blue])
      #expect(model.humanTurn)
      #expect(model.failure == nil)
    }
  }
#endif
