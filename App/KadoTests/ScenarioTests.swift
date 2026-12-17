#if DEBUG
  import KadoRules
  import KadoMatchmaking
  import Testing
  @testable import Kado

  @MainActor
  struct ScenarioTests {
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
