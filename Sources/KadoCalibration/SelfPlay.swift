import Foundation
import KadoAI
import KadoRules

struct Match: Sendable {
  let levels: Seats<Level>
  let seed: UInt64

  func play() async throws -> Scores {
    var random = RandomStream(seed: seed)
    var position = Position()
    while let player = position.turn {
      let agent = Opponent(level: levels[player])
      guard
        let move = try await agent.chooseMove(
          in: position, seed: random.next(), parallelReplies: false)
      else {
        throw CalibrationError.missingMove
      }
      try position.play(move)
    }
    return position.finalScores!
  }
}

enum SelfPlay {
  static let workerLimit = min(12, ProcessInfo.processInfo.activeProcessorCount)

  static func play(_ matches: [Match], workers: Int) async throws -> [Scores] {
    let workers = max(1, min(workers, workerLimit, matches.count))
    return try await withThrowingTaskGroup(of: (Int, [Scores]).self) { group in
      for worker in 0..<workers {
        group.addTask {
          var results: [Scores] = []
          for index in stride(from: worker, to: matches.count, by: workers) {
            results.append(try await matches[index].play())
          }
          return (worker, results)
        }
      }
      var results = Array(
        repeating: Scores(blue: 0, yellow: 0, red: 0, green: 0), count: matches.count)
      for try await (worker, scores) in group {
        for (offset, score) in scores.enumerated() {
          results[worker + offset * workers] = score
        }
      }
      return results
    }
  }

  static func schedule(rounds: Int, seed: UInt64) -> [Match] {
    var random = RandomStream(seed: seed)
    var matches: [Match] = []
    let levels = Level.allCases
    for _ in 0..<rounds {
      for low in levels.indices {
        for high in (low + 1)..<levels.count {
          let repeats: Int =
            switch high - low {
            case 1: 8
            case 2: 4
            case 3: 2
            default: 1
            }
          for _ in 0..<repeats {
            let left = max(0, low - 2)
            let right = min(levels.count - 1, high + 2)
            let third = left + random.index(below: right - left + 1)
            let fourth = left + random.index(below: right - left + 1)
            var group = [levels[low], levels[high], levels[third], levels[fourth]]
            group.swapAt(1, 1 + random.index(below: 3))
            for _ in 0..<4 {
              let seats = Seats(blue: group[0], yellow: group[1], red: group[2], green: group[3])
              matches.append(Match(levels: seats, seed: random.next()))
              group.append(group.removeFirst())
            }
          }
        }
      }
    }
    return matches
  }
}
