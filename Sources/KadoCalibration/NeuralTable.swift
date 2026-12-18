import Foundation
import KadoAI
import KadoRules

struct PlayedTable: Sendable {
  let seats: [Entrant]
  let scores: Scores
  let moves: [Int]
  let nearDeadline: [Int]
  var milliseconds = Array(repeating: [Double](), count: 4)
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
    var times = Array(repeating: [Double](), count: 4)
    while let player = position.turn {
      let index = player.rawValue
      let start = ContinuousClock.now
      guard
        let move = try await seats[index].move(in: position, seed: random.next(), network: network)
      else {
        throw CalibrationError.missingMove
      }
      let duration = start.duration(to: .now)
      times[index].append(duration.milliseconds)
      if duration >= seats[index].budget { nearDeadline[index] += 1 }
      moves[index] += 1
      try position.play(move)
    }
    return PlayedTable(
      seats: seats, scores: position.finalScores!, moves: moves, nearDeadline: nearDeadline,
      milliseconds: times)
  }

  static func play(_ tables: [Self], network: any PositionEvaluator, workers: Int) async throws
    -> [PlayedTable]
  {
    try await withThrowingTaskGroup(of: (Int, PlayedTable).self) { group in
      var results = [PlayedTable?](repeating: nil, count: tables.count)
      let start = ContinuousClock.now
      for (index, table) in tables.enumerated() {
        if index >= workers, let (finished, result) = try await group.next() {
          results[finished] = result
          if (index - workers + 1).isMultiple(of: 64) {
            let progress =
              "played \(index - workers + 1)/\(tables.count) in \(start.duration(to: .now))\n"
            try FileHandle.standardError.write(contentsOf: Data(progress.utf8))
          }
        }
        group.addTask { (index, try await table.play(network)) }
      }
      for try await (index, result) in group { results[index] = result }
      return results.map { $0! }
    }
  }
}
