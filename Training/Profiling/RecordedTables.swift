import Foundation
import KadoRules

@main
struct RecordedTables {
  struct Sample: Decodable {
    let game: Int
    let gameSeed: UInt64
    let record: GameRecord
    let roles: [String]
    let scores: Scores
  }

  struct Turns: Encodable {
    let game: Int
    let plies: [Int]
    let players: [Player]
    let openings: [Int]
    let moves: Int
    let afterPass: Int
  }

  static func verify(_ sample: Sample) throws -> Turns {
    precondition(sample.roles.count == Player.allCases.count)
    var board = Position()
    var plies = [Int]()
    var players = [Player]()
    var openings = [Int]()
    var afterPass = 0
    for (ply, move) in sample.record.moves.enumerated() {
      guard let actor = board.turn else { throw RuleViolation.gameOver }
      if sample.roles[actor.rawValue] == "D1" {
        plies.append(ply)
        players.append(actor)
        if board[actor].inventory.piecesLeft == Piece.allCases.count {
          openings.append(ply)
        }
        if Player.allCases.contains(where: { board[$0].hasPassed }) { afterPass += 1 }
      }
      try board.play(move)
    }
    precondition(openings == sample.roles.indices.filter { sample.roles[$0] == "D1" })
    precondition(board.isFinished && board.finalScores == sample.scores)
    return Turns(
      game: sample.game, plies: plies, players: players, openings: openings,
      moves: sample.record.moves.count, afterPass: afterPass)
  }

  static func main() throws {
    let decoder = JSONDecoder()
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    while let line = readLine() {
      let sample = try decoder.decode(Sample.self, from: Data(line.utf8))
      var result = try encoder.encode(verify(sample))
      result.append(10)
      try FileHandle.standardOutput.write(contentsOf: result)
    }
  }
}
