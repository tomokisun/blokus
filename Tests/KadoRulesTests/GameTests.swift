import Foundation
import KadoRules
import Testing

struct GameTests {
  @Test func passesArePermanentAndReplayReconstructsBothLiveAndFinishedGames() throws {
    var game = Game()
    var retired = Set<Player>()
    var playedAfterPass = false
    while let turn = game.position.turn {
      try #require(game.record.moves.count < 84)
      for player in Player.allCases {
        if game.position[player].hasPassed { retired.insert(player) }
        if retired.contains(player) {
          #expect(game.position[player].isOut)
          #expect(game.position.legalMoves(for: player).isEmpty)
          #expect(turn != player)
        }
      }
      if !retired.isEmpty { playedAfterPass = true }
      let legal = game.position.legalMoves()
      try #require(legal.isEmpty == false)
      let move = legal[(game.record.moves.count * 31 + 11) % legal.count]
      try game.play(move)
      let encoded = try JSONEncoder().encode(game.record)
      let saved = try JSONDecoder().decode(GameRecord.self, from: encoded)
      #expect(try Game(record: saved) == game)
    }
    #expect(playedAfterPass)
    #expect(game.position.isFinished)
    #expect(game.position.legalMoves().isEmpty)
    let scores = try #require(game.position.finalScores)
    for player in Player.allCases {
      #expect(game.position[player].isOut)
      #expect(game.position.legalMoves(for: player).isEmpty)
      #expect(scores[player] == game.position[player].score)
    }
    let ended = game
    #expect(throws: RuleViolation.gameOver) { try game.play(move(.monomino, 0, 0)) }
    #expect(game == ended)
  }

  @Test func illegalMovesInASaveAreRejectedAtTheFirstInvalidTurn() {
    let record = GameRecord(moves: [move(.domino, 19, 0), move(.o4, 2, 3)])
    #expect(throws: RuleViolation.mustCoverStart) { try Game(record: record) }
  }
}
