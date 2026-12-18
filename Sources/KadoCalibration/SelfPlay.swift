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

  static let anchors = Level.allCases.prefix(
    Level.strongest.isLongThink ? 26 : Level.strongestSearch.rawValue)

  static func schedule(rounds: Int, seed: UInt64) -> [Match] {
    var random = RandomStream(seed: seed)
    var matches: [Match] = []
    let levels = Level.allCases
    let additions = levels.dropFirst(anchors.count)
    for _ in 0..<rounds {
      let shift = random.index(below: additions.count)
      for offset in 0..<additions.count {
        let index = additions.startIndex + (offset + shift) % additions.count
        let previous = levels[index - 1]
        let other =
          random.index(below: 3) == 0
          ? levels[anchors.count - 2]
          : additions[additions.startIndex + random.index(below: additions.count)]
        var group = [levels[index], previous, anchors.last!, other]
        group.swapAt(1, 1 + random.index(below: 3))
        matches += rotations(of: group, random: &random)
      }
    }
    return matches
  }

  static func challenge(
    rounds: Int, seed: UInt64, champion: Level = .strongest, anchor: Level = SelfPlay.anchors.last!
  ) -> [Match] {
    var random = RandomStream(seed: seed)
    return (0..<rounds).flatMap { _ in
      rotations(of: [champion, anchor, anchor, anchor], random: &random)
    }
  }

  private static func rotations(of levels: [Level], random: inout RandomStream) -> [Match] {
    var group = levels
    return (0..<4).map { _ in
      let seats = Seats(blue: group[0], yellow: group[1], red: group[2], green: group[3])
      group.append(group.removeFirst())
      return Match(levels: seats, seed: random.next())
    }
  }
}
