#if DEBUG
  import KadoAI
  import KadoRules
  import KadoMatchmaking
  import Testing
  @testable import Kado

  @MainActor
  struct ScenarioTests {
    @Test(arguments: Player.allCases)
    func theMixedLongThinkTableLeavesTheForcedSeatFree(_ human: Player) throws {
      let model = GameModel.launch(arguments: [
        "-human-color", String(describing: human), "-scenario", "opening", "-mixed-long-table",
      ])
      let match = try #require(model.match)
      #expect(match.human == human)
      #expect(match.table[human] == nil)
      #expect(
        match.table.computers.compactMap { match.table[$0]?.rawValue }.sorted() == [27, 27, 28])
      #expect(match.table[match.table.rivalSeat]?.rawValue == 28)
      #expect(match.table.uniqueLeader)
      #expect(!ComputerTable.longThinkTable.assigning(match.table.seating).uniqueLeader)
      model.home()
    }

    @Test func forcingANeuralTablePreservesTheHumanOpeningAndDoesNotRewriteSavedSeats() throws {
      let opening = GameModel.launch(arguments: ["-scenario", "opening", "-neural-table"])
      let match = try #require(opening.match)
      #expect(opening.humanTurn)
      #expect(match.table == .neuralTable)
      #expect(match.table.firstOther.rawValue == 25)
      #expect(match.table.rival.rawValue == 26)
      #expect(match.table.secondOther.rawValue == 25)
      #expect(opening.homeTable == match.table)
      #expect(opening.profile.nextTable != match.table)
      let saved = GameModel.launch(arguments: ["-scenario", "resume", "-neural-table"])
      #expect(saved.homeTable != .neuralTable)
      #expect(saved.homeTable == saved.match?.table)
      #expect(saved.nextTable == .neuralTable)
    }

    @Test func theLaunchedAppUsesAcceptedNetworkPredictionsForBothNewLevels() async throws {
      var position = Position()
      try position.play(#require(position.legalMoves().first))
      for level in [ComputerTable.neuralTable.firstOther, ComputerTable.neuralTable.rival] {
        let counter = NeuralTrace.Counter()
        let deadline = ContinuousClock.now + .seconds(10)
        var move: Move?
        while ContinuousClock.now < deadline {
          move = try await Opponent.$traceNeural.withValue(counter.record) {
            try await ComputerEngine.choose(in: position, level: level, seed: 7039)
          }
          if counter.counts.evaluated > 0 { break }
          try await Task.sleep(for: .milliseconds(50))
        }
        try #require(counter.counts.evaluated > 0)
        try position.play(#require(move))
      }
      #expect(position.turn == .green)
    }

    @Test func aFullBarMeansAllPiecesWerePlacedAndANoMovesBadgeMeansSomeRemain() throws {
      let opening = Match(table: PlayerProfile().nextTable, seed: 5)
      #expect(SeatStatus(.blue, in: opening).progress == 0)
      #expect(SeatStatus(.blue, in: opening).active)
      let middle = try #require(try Scenario.thinking.state().match)
      #expect(SeatStatus(.yellow, in: middle).activity == .thinking)
      let out = try #require(try Scenario.out.state().match)
      #expect(SeatStatus(.blue, in: out).activity == .blocked)
      #expect(SeatStatus(.blue, in: out).progress < 1)
      let win = try #require(try Scenario.win.state().match)
      #expect(SeatStatus(.blue, in: win).activity == .complete)
      #expect(SeatStatus(.blue, in: win).progress == 1)
    }

    @Test func measuringAndReviewScenariosAreDifferentViewsOfVerifiedRecords() throws {
      let second = try Scenario.second.state()
      let first = try Scenario.initialResult.state()
      let match = try #require(first.match)
      #expect(second.match?.history == Array(match.history.prefix(4)))
      #expect(first.profile.measuringProgress == 1)
      #expect(first.profile.shownRating == nil)
      let board = GameModel.launch(arguments: ["-scenario", "final-board"])
      #expect(board.page == .finalBoard)
      #expect(try board.match?.position == Scenario.win.state().match?.position)
    }

    @Test func aWinAndItsPreviewShareTheSameVerifiedOpening() throws {
      let history = try Scenario.progress.state()
      #expect(history.profile.gamesPlayed == 30)
      #expect(history.profile.placements.first == 9)
      #expect((1220...1260).contains(history.profile.rating))
      let scene = GameModel.launch(arguments: ["-scenario", "dragging-preview"])
      let game = try #require(scene.match)
      let move = try #require(scene.previewMove)
      #expect(game.position.isLegal(move))
      #expect(game.position.turn == .blue)
      let win = try Scenario.win.state()
      let final = try #require(win.match)
      #expect(Array(final.history.prefix(Scenario.preview.checkpoint)) == game.history)
      #expect(final.history[Scenario.preview.checkpoint].move == move)
      #expect(final.rank(of: .blue) == .first)
      #expect(final.position.finalScores?.blue == 20)
      #expect(win.profile.rating > history.profile.rating)
    }

    @Test func computerCapturesAreRealTurnsAndCanStillBeSkippedAfterBluePasses() async throws {
      let thinking = GameModel.launch(arguments: ["-scenario", "thinking"])
      #expect(thinking.thinking == .yellow)
      #expect(thinking.match?.history.count == 33)
      let out = GameModel.launch(arguments: ["-scenario", "out-of-moves"])
      #expect(out.humanOut)
      #expect(out.match?.position.isFinished == false)
      let priorGames = out.profile.gamesPlayed
      out.skipToResult()
      await out.waitForTurns()
      #expect(out.page == .result)
      #expect(out.match?.position.isFinished == true)
      #expect(out.profile.gamesPlayed == priorGames + 1)
    }

    @Test func aSingleOpponentReplyLeavesAReadableExitUntilThePlayerSkipsTheFinalBeat() async throws
    {
      for sample in try RecordedGame.library() {
        var game = Match(table: PlayerProfile().nextTable, seed: sample.seed)
        for move in sample.record.moves.dropLast() { try game.play(move) }
        guard game.position[.blue].hasPassed else { continue }
        let model = GameModel(store: .temporary, archive: Archive(match: game)) { _, _, _ in
          sample.record.moves.last
        }
        model.play()
        for _ in 0..<60 where model.match?.position.isFinished != true {
          try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.match?.position.isFinished == true)
        #expect(model.page == .game)
        #expect(model.match?.humanExit == Words.noMoves)
        model.skipToResult()
        await model.waitForTurns()
        #expect(model.page == .result)
        #expect(model.match?.humanExit == Words.noMoves)
        #expect(model.profile.gamesPlayed == 1)
        return
      }
      Issue.record("Missing final opponent turn after blue has passed")
    }

    @Test func automaticPassesAndSkipReachTheSameSettledResult() async throws {
      let games = try RecordedGame.library()
      for sample in games {
        var game = Match(table: PlayerProfile().nextTable, seed: sample.seed)
        for move in sample.record.moves {
          try game.play(move)
          guard game.position[.blue].hasPassed, !game.position.isFinished else { continue }
          let moves = sample.record.moves
          let model = GameModel(store: .temporary, archive: Archive(match: game)) { _, _, seed in
            moves[Int(seed &- sample.seed)]
          }
          model.play()
          #expect(model.humanOut)
          model.skipToResult()
          await model.waitForTurns()
          #expect(model.page == .result)
          #expect(model.profile.gamesPlayed == 1)
          #expect(try model.match?.position == sample.record.replay())
          return
        }
      }
      Issue.record("Expected a game where blue passes before another color")
    }
  }
#endif
