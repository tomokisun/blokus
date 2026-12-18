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

  @Test func aSavedOpeningHasStableGeometryAndResumesWithYellow() throws {
    let json = """
      {"setup":"fourCorners","moves":[
        {"orientation":{"piece":1,"index":1},"origin":{"row":18,"column":0}}
      ]}
      """
    let record = try JSONDecoder().decode(GameRecord.self, from: Data(json.utf8))
    #expect(record.human == .blue)
    let position = try record.replay()
    #expect(position.turn == .yellow)
    #expect(position[.blue].inventory.lastPiece == .domino)
    #expect(Array(position.occupied) == [Cell(row: 18, column: 0), Cell(row: 19, column: 0)])
  }

  @Test(arguments: Player.allCases)
  func theHumanColourSurvivesReplayWithoutChangingTheFirstTurn(_ human: Player) throws {
    var game = Game(human: human)
    #expect(game.position.turn == .blue)
    for seat in Player.allCases {
      try #require(game.position.turn == seat)
      try game.play(Move(orientation: Piece.monomino.initialOrientation, origin: seat.start))
    }
    let restored = try JSONDecoder().decode(
      GameRecord.self, from: JSONEncoder().encode(game.record))
    #expect(restored.human == human)
    #expect(try Game(record: restored) == game)
  }

  @Test func illegalMovesInASaveAreRejectedAtTheFirstInvalidTurn() {
    let record = GameRecord(moves: [move(.domino, 19, 0), move(.o4, 2, 3)])
    #expect(throws: RuleViolation.mustCoverStart) { try Game(record: record) }
  }
}
