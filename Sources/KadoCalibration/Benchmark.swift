import Foundation
import KadoAI
import KadoRules

enum Benchmark {
  @concurrent
  static func run(games: Int, seed: UInt64) async throws {
    var random = RandomStream(seed: seed)
    let opening = ContinuousClock.now
    let first = Position().legalMoves()
    print("cold opening", first.count, "moves", opening.duration(to: .now))
    let positions = try await corpus(games: games, random: &random)
    let passes = 100
    let start = ContinuousClock.now
    var moves = 0
    for _ in 0..<passes {
      for position in positions { moves += position.legalMoves().count }
    }
    let seconds = start.duration(to: .now).milliseconds / 1000
    let calls = positions.count * passes
    print("legal lists", calls, "placements", moves, "seconds", seconds)
    print("lists/s", Int(Double(calls) / seconds), "placements/s", Int(Double(moves) / seconds))
    print("level samples mean_ms p50_ms p95_ms max_ms")
    for level in Level.allCases {
      let opponent = Opponent(level: level)
      var samples: [Double] = []
      for position in positions {
        let moveSeed = random.next()
        let begin = ContinuousClock.now
        let move = try await opponent.chooseMove(in: position, seed: moveSeed)
        samples.append(begin.duration(to: .now).milliseconds)
        guard let move, position.isLegal(move) else { throw CalibrationError.missingMove }
      }
      samples.sort()
      let mean = samples.reduce(0, +) / Double(samples.count)
      let times = [
        mean, samples[samples.count / 2], samples[(samples.count * 95 - 1) / 100], samples.last!,
      ]
      print(
        level.rawValue, samples.count,
        times.map { String(format: "%.4f", $0) }.joined(separator: " "))
    }
  }

  @concurrent
  static func corpus(games: Int, random: inout RandomStream) async throws -> [Position] {
    var positions: [Position] = []
    let anchors = Level.allCases.prefix(20)
    for game in 0..<games {
      var position = Position()
      while let turn = position.turn {
        positions.append(position)
        let index =
          game.isMultiple(of: 2)
          ? (game / 2 + 5 * turn.rawValue) % anchors.count
          : anchors.count - 1 - (game / 2 + turn.rawValue) % 4
        let opponent = Opponent(level: anchors[index])
        guard
          let move = try await opponent.chooseMove(
            in: position, seed: random.next(), parallelReplies: false
          )
        else {
          throw CalibrationError.missingMove
        }
        try position.play(move)
      }
    }
    return positions
  }
}

extension Duration {
  var milliseconds: Double {
    Double(components.seconds) * 1000 + Double(components.attoseconds) * 1e-15
  }
}
