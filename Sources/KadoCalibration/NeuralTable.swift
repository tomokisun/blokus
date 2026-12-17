import Foundation
import KadoAI
import KadoRules

struct PlayedTable: Sendable {
  let seats: [Entrant]
  let scores: Scores
  let moves: [Int]
  let nearDeadline: [Int]
}

struct NeuralTable: Sendable {
  let seats: [Entrant]
  let seed: UInt64

  @concurrent
  func play(_ network: any PositionEvaluator) async throws -> PlayedTable {
    var random = RandomStream(seed: seed)
    var position = Position()
    var moves = [Int](repeating: 0, count: 4)
    var nearDeadline = moves
    while let player = position.turn {
      let index = player.rawValue
      let start = ContinuousClock.now
      guard
        let move = try await seats[index].move(in: position, seed: random.next(), network: network)
      else {
        throw CalibrationError.missingMove
      }
      if start.duration(to: .now) >= SearchLimit.moveBudget { nearDeadline[index] += 1 }
      moves[index] += 1
      try position.play(move)
    }
    return PlayedTable(
      seats: seats, scores: position.finalScores!, moves: moves, nearDeadline: nearDeadline)
  }

  static func play(_ tables: [Self], network: any PositionEvaluator, workers: Int) async throws
    -> [PlayedTable]
  {
    try await withThrowingTaskGroup(of: (Int, PlayedTable).self) { group in
      var results = [PlayedTable?](repeating: nil, count: tables.count)
      for (index, table) in tables.enumerated() {
        if index >= workers, let (finished, result) = try await group.next() {
          results[finished] = result
        }
        group.addTask { (index, try await table.play(network)) }
      }
      for try await (index, result) in group { results[index] = result }
      return results.map { $0! }
    }
  }
}
