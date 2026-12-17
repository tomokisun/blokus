import KadoRules
import Testing

@testable import KadoAI

struct TournamentSearchTests {
  private let additions = Level.allCases.dropFirst(20)

  @Test func everyAddedLevelReturnsALegalMoveAndStopsAtGameEnd() async throws {
    let game = try sampleGame()
    #expect(additions.isEmpty == false)
    for level in additions {
      let opponent = Opponent(level: level)
      for ply in [0, 15, 32, 49, game.count - 2] {
        let position = game[ply]
        let move = try #require(try await opponent.chooseMove(in: position, seed: UInt64(ply)))
        #expect(position.isLegal(move))
      }
      let ended = try #require(game.last)
      #expect(try await opponent.chooseMove(in: ended, seed: 0) == nil)
    }
  }

  @Test func eachNewLevelRepeatsSeededDecisionsAcrossDifferentSeats() async throws {
    let game = try sampleGame()
    for level in additions {
      let opponent = Opponent(level: level)
      for ply in [1, 18, 47, 56] {
        let position = game[ply]
        let seed = UInt64(721 + ply)
        let move = try #require(try await opponent.chooseMove(in: position, seed: seed))
        let repeated = try await opponent.chooseMove(in: position, seed: seed)
        #expect(repeated == move, "Level \(level.rawValue), ply \(ply)")
      }
    }
  }

  @Test func theLastActiveSeatFindsTheFinishThatLeavesOnlyThirteenSquares() async throws {
    var position = try sampleGame(offset: 13)[58]
    try #require(position.turn == .green)
    try #require(Player.allCases.allSatisfy { $0 == .green || position[$0].isOut })
    let opponent = Opponent(level: .strongest)
    while !position.isFinished {
      let move = try #require(try await opponent.chooseMove(in: position, seed: 43))
      try position.play(move)
    }
    #expect(position.finalScores?[.green] == -13)
  }

  @Test func anExpiredSearchStillReturnsALegalMove() throws {
    let position = try sampleGame()[32]
    let player = try #require(position.turn)
    let plan = SearchPlan(
      level: Level.strongest.rawValue, pieces: position[player].inventory.piecesLeft)
    let search = TournamentSearch(
      position: position, player: player, plan: plan, limit: SearchLimit(deadline: .now))
    #expect(position.isLegal(try search.select(seed: 41)))
  }

  #if !DEBUG
    private func openBoard() throws -> Position {
      var position = Position()
      for index in [22, 50, 50, 50, 107, 193, 136, 100, 183, 335, 519, 456, 512, 630, 477, 430] {
        let moves = position.legalMoves()
        try #require(moves.indices.contains(index))
        try position.play(moves[index])
      }
      try #require(position.legalMoves().count > 800)
      return position
    }

    @Test func theReferenceFinishesAnOpenBoardPlayoutWithinTheAppDeadline() async throws {
      let position = try openBoard()
      let player = try #require(position.turn)
      let field = Territory(position, for: player)
      let best = try #require(
        position.placements().max { field.value(of: $0) < field.value(of: $1) })
      let start = ContinuousClock.now
      let result = try await MoveAnalysis.analyze(best.move, in: position)
      let elapsed = start.duration(to: .now)
      #expect(elapsed <= .milliseconds(250))
      #expect(result.rankPercentile == 1)
      #expect(try #require(result.forecastPercentile) > 0)
    }

    @Test func anOpenBoardWithOverEightHundredMovesRepeatsWithinTheDeadline() async throws {
      let position = try openBoard()
      let opponent = Opponent(level: .strongest)
      var selected: [Move] = []
      for _ in 0..<2 {
        let begin = ContinuousClock.now
        let move = try await opponent.chooseMove(in: position, seed: 511)
        #expect(begin.duration(to: .now) <= .milliseconds(350))
        selected.append(try #require(move))
      }
      #expect(position.isLegal(selected[0]))
      #expect(selected[0] == selected[1])
    }

    @Test func releaseDecisionsStayWithinTheMacBudgetFromOpeningToForcedPasses() async throws {
      let game = try sampleGame()
      for level in additions {
        let opponent = Opponent(level: level)
        for ply in stride(from: 0, to: game.count - 1, by: 3) {
          let position = game[ply]
          let begin = ContinuousClock.now
          let move = try await opponent.chooseMove(in: position, seed: UInt64(ply + 308))
          let elapsed = begin.duration(to: .now)
          #expect(elapsed <= .milliseconds(350), "Level \(level.rawValue), ply \(ply)")
          #expect(position.isLegal(try #require(move)))
        }
      }
    }
  #endif

  private func sampleGame(offset: Int = 5) throws -> [Position] {
    var position = Position()
    var positions = [position]
    while !position.isFinished {
      let moves = position.legalMoves()
      let index = ((positions.count - 1) * 71 + offset) % moves.count
      try position.play(moves[index])
      positions.append(position)
    }
    try #require(positions.count > 57)
    return positions
  }
}
