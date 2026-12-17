import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

struct ResumeTests {
  private struct Snapshot: Codable {
    let record: GameRecord
    let profile: PlayerProfile
    let table: ComputerTable
    let seed: UInt64
  }

  @Test func resumingAComputerTurnPreservesTheTableMoveAndFinalRatingChange() async throws {
    let profile = PlayerProfile()
    let table = profile.nextTable
    var game = Game()
    let first = try #require(game.position.legalMoves().last)
    try game.play(first)
    let saved = Snapshot(record: game.record, profile: profile, table: table, seed: 557)
    let data = try JSONEncoder().encode(saved)
    let restored = try JSONDecoder().decode(Snapshot.self, from: data)
    let uninterrupted = try await finish(game, table: table, seed: saved.seed)
    let continued = try await finish(
      Game(record: restored.record), table: restored.table, seed: restored.seed)
    #expect(uninterrupted.record == continued.record)
    let scores = try #require(uninterrupted.position.finalScores)
    let replayedScores = try #require(continued.position.finalScores)
    var original = profile
    var resumed = restored.profile
    let change = original.finish(scores, against: table)
    #expect(resumed.finish(replayedScores, against: restored.table) == change)
    #expect(resumed.gamesPlayed == 1)
    #expect(resumed == original)
  }

  private func finish(_ start: Game, table: ComputerTable, seed: UInt64) async throws -> Game {
    var game = start
    while let turn = game.position.turn {
      let move: Move
      if let level = table[turn] {
        let moveSeed = seed &+ UInt64(game.record.moves.count)
        move = try #require(
          try await Opponent(level: level).chooseMove(in: game.position, seed: moveSeed))
      } else {
        #expect(turn == .blue)
        move = try #require(game.position.legalMoves().last)
      }
      try game.play(move)
    }
    return game
  }
}
