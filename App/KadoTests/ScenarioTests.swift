#if DEBUG
  import KadoAI
  import KadoRules
  import KadoMatchmaking
  import Testing
  @testable import Kado

  @MainActor
  struct ScenarioTests {
    @Test(arguments: Player.allCases)
    func closingPreviewsAreLegalAndLeadToTheRecordedFinish(_ player: Player) throws {
      for name in ["last-turn", "before-pass"] {
        let model = GameModel.launch(arguments: [
          "-scenario", name, "-human-color", String(describing: player),
        ])
        defer { model.home() }
        var match = try #require(model.match)
        #expect(match.isHumanTurn)
        let move = try #require(model.previewMove)
        #expect(match.board.isLegal(move))
        try match.play(match.perspective.canonical(move))
        if name == "last-turn" {
          let scores = try #require(match.position.finalScores)
          #expect(match.skippableExit == nil)
          #expect(scores.place(of: player) == (player == .red ? .second : .first))
        } else {
          #expect(!match.position.isFinished)
        }
      }
    }

    @Test func finishingTheSampleTurnsOverToADifferentHumanWithoutAForcedSeat() throws {
      let data = try Scenario.lastTurn.state()
      #expect(data.seatCycle.next.human != data.match?.human)
    }

    @Test func unsupervisedRecordingsLetTheRealSearchFinishWithoutAHurryTap() throws {
      let recorded = GameModel.launch(arguments: ["-scenario", "thinking", "-run-scenario"])
      defer { recorded.home() }
      let paused = GameModel.launch(arguments: ["-scenario", "thinking"])
      defer { paused.home() }
      let before = try #require(recorded.match)
      #expect(recorded.runningScenario)
      #expect(recorded.capturePly == nil)
      #expect(!recorded.hurrying)
      #expect(!paused.runningScenario)
      #expect(paused.capturePly == before.moveSeed)
      #expect(paused.match?.position == before.position)
    }

    @Test func theFirstHandoffProbeRequiresAnExplicitRunFlagAndUsesThePlayersStartingCorner() throws
    {
      let idle = GameModel.launch(arguments: ["-scenario", "opening"])
      defer { idle.home() }
      #expect(idle.previewMove == nil)
      let running = GameModel.launch(arguments: ["-scenario", "opening", "-run-scenario"])
      defer { running.home() }
      let preview = try #require(running.previewMove)
      #expect(preview.piece == .v5)
      #expect(preview.cells.contains(Player.blue.start))
      #expect(running.match?.board.isLegal(preview) == true)
      #expect(running.match?.history.isEmpty == true)
    }

    @Test func repeatedIsolatedCapturesStartWithTheSameWelcomeDeal() throws {
      let first = try Scenario.opening.state()
      let repeated = try Scenario.opening.state()
      #expect(first.seatCycle == repeated.seatCycle)
      #expect(first.seatCycle.next.human == .blue)
    }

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
      #expect(match.table == ComputerTable.neuralTable.assigning(match.table.seating))
      #expect(match.table.firstOther.rawValue == 25)
      #expect(match.table.rival.rawValue == 26)
      #expect(match.table.secondOther.rawValue == 25)
      #expect(opening.homeTable == match.table)
      #expect(opening.profile.nextTable != match.table)
      let saved = GameModel.launch(arguments: ["-scenario", "resume", "-neural-table"])
      #expect(saved.homeTable != .neuralTable)
      #expect(saved.homeTable == saved.match?.table)
      #expect(saved.nextTable == ComputerTable.neuralTable.assigning(saved.nextTable.seating))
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

    @Test(arguments: Player.allCases)
    func everyCaptureShowsTheRequestedPlayerOnTheirRealTurnOrWinningBoard(_ player: Player) throws {
      let arguments = ["-human-color", String(describing: player), "-scenario"]
      for scene in [Scenario.midgame, .second, .preview, .precise] {
        let session = GameModel.launch(arguments: arguments + [scene.rawValue])
        let match = try #require(session.match)
        #expect(match.human == player)
        #expect(match.game.record.human == player)
        #expect(session.humanTurn)
        #expect(match.position.turn == player)
        #expect(match.board == match.position.viewed(from: BoardPerspective(player)))
        if scene == .preview || scene == .precise {
          let ghost = try #require(session.previewMove)
          #expect(match.board.isLegal(ghost))
          #expect(match.position.isLegal(match.perspective.canonical(ghost)))
          for side in [355.0, 414.0] {
            let geometry = DragGeometry(viewport: BoardViewport(), side: side)
            let contact = geometry.touchForPreview(of: ghost)
            #expect(geometry.proposal(at: contact, facing: ghost.orientation) == ghost)
          }
        }
      }
      let win = try Scenario.win.state(human: player)
      let game = try #require(win.match)
      #expect(game.rank(of: player) == .first)
      #expect(win.profile.lastChange?.human == player)
      #expect((win.profile.lastChange?.delta ?? 0) > 0)
      let out = try #require(try Scenario.out.state(human: player).match)
      #expect(out.humanState.hasPassed)
      #expect(!out.position.isFinished)
    }

    @Test func theThirtyHistoricalGamesCoverFullCyclesWithOnlyTheSeatedPlayersEvidence() throws {
      let games = Array(try RecordedGame.library().dropLast())
      #expect(games.first?.record.human == .blue)
      for i in stride(from: 1, to: games.count - 3, by: 4) {
        #expect(Set(games[i..<(i + 4)].map { $0.record.human }) == Set(Player.allCases))
      }
      for game in games {
        let player = game.record.human
        #expect(game.table?.human == player)
        let decisions = try #require(game.analyses)
        #expect(decisions.allSatisfy { $0.player == player })
        var position = Position()
        var index = 0
        for move in game.record.moves {
          if position.turn == player {
            try #require(decisions.indices.contains(index))
            try #require(decisions[index].move == move && decisions[index].piecesPlaced == index)
            index += 1
          }
          try position.play(move)
        }
        #expect(position.isFinished)
        #expect(decisions.count == index)
      }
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
        #expect(model.match?.skippableExit == Words.noMoves)
        model.skipToResult()
        await model.waitForTurns()
        #expect(model.page == .result)
        #expect(model.match?.humanExit == Words.noMoves)
        #expect(model.match?.skippableExit == nil)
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
