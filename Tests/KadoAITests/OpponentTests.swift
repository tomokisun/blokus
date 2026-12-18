import KadoAI
import KadoRules
import Testing

struct OpponentTests {
  @Test func theOriginalLevelsKeepTheirSeededOpeningMiddleAndLateMoves() async throws {
    let expected = [
      0: [14, 10, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 53, 54, 50, 50, 50],
      33: [
        12, 149, 149, 149, 149, 149, 149, 166, 166, 166, 166, 166, 166, 166, 166, 166, 120, 120,
        120, 126,
      ],
      45: [36, 48, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 54, 14, 54, 54, 8, 1],
    ]
    var position = Position()
    for ply in 0...45 {
      let moves = position.legalMoves()
      if let indices = expected[ply] {
        for (level, index) in zip(Level.allCases, indices) {
          let move = try await Opponent(level: level).chooseMove(in: position, seed: 541)
          #expect(move == moves[index], "Level \(level.rawValue), ply \(ply)")
        }
      }
      try position.play(moves[(ply * 71 + 5) % moves.count])
    }
  }

  @Test func seededDecisionsAreRepeatableAndLegalForEverySeatUntilTheGameEnds() async throws {
    var position = Position()
    var decision = 0
    while position.turn != nil {
      let opponent = Opponent(level: Level.allCases[decision % 20])
      let seed = UInt64(decision)
      let move = try #require(try await opponent.chooseMove(in: position, seed: seed))
      let repeated = try await opponent.chooseMove(in: position, seed: seed)
      #expect(repeated == move)
      #expect(position.isLegal(move))
      try position.play(move)
      decision += 1
    }
    #expect(decision >= 20)
    let ended = try await Opponent(level: .strongest).chooseMove(in: position, seed: 0)
    #expect(ended == nil)
  }

  @Test func parallelSearchReturnsTheSameMoveForSimultaneousRequests() async throws {
    var game = Game()
    for ply in 0..<32 {
      let moves = game.position.legalMoves()
      try #require(moves.isEmpty == false)
      try game.play(moves[(ply * 71 + 5) % moves.count])
    }
    let position = game.position
    try #require(position.legalMoves().count >= 8)
    let expert = Opponent(level: try #require(Level(rawValue: 20)))
    async let a = expert.chooseMove(in: position, seed: 727)
    async let b = expert.chooseMove(in: position, seed: 727)
    let (first, second) = try await (a, b)
    let selected = try #require(first)
    #expect(position.isLegal(selected))
    #expect(second == selected)
    let serial = try await expert.chooseMove(in: position, seed: 727, parallelReplies: false)
    #expect(serial == selected)
  }

  @Test func cancellingARequestDoesNotProduceAPlacement() async {
    let request = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await Opponent(level: .strongest).chooseMove(in: Position(), seed: 0)
    }
    await #expect(throws: CancellationError.self) { try await request.value }
  }

  @Test func aNoviceOpensWithVariedLargerPieces() async throws {
    let opponent = Opponent(level: .weakest)
    var pieces = Set<Piece>()
    for seed in 0..<128 {
      let move = try #require(try await opponent.chooseMove(in: Position(), seed: UInt64(seed)))
      pieces.insert(move.piece)
    }
    #expect(pieces.count > 5)
    #expect(pieces.allSatisfy { $0.size >= 3 })
  }

  @Test func theStrongestLevelWinsMostGamesAgainstThreeNovicesFromEverySeat() async throws {
    let wins = try await withThrowingTaskGroup(of: Int.self) { group in
      for seat in Player.allCases {
        group.addTask {
          var count = 0
          for game in [seat.rawValue, seat.rawValue + 4] {
            if try await Self.expertWins(game: game) { count += 1 }
          }
          return count
        }
      }
      var wins = 0
      for try await count in group { wins += count }
      return wins
    }
    #expect(wins >= 7)
  }

  private static func expertWins(game: Int) async throws -> Bool {
    let expert = Player.allCases[game % 4]
    var position = Position()
    var seed = UInt64(game * 1000 + 97)
    while let player = position.turn {
      let level: Level = player == expert ? .strongest : .weakest
      let move = try #require(try await Opponent(level: level).chooseMove(in: position, seed: seed))
      try position.play(move)
      seed += 1
    }
    let scores = try #require(position.finalScores)
    return Player.allCases.allSatisfy { $0 == expert || scores[$0] < scores[expert] }
  }
}
