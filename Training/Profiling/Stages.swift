import Darwin
import KadoRules

package enum Stages {
  package struct Sample: Encodable {
    let start: UInt64
    let wall: UInt64
    let cpu: UInt64
    let checksum: UInt64
  }

  private struct Frame {
    let board: Position
    let mover: Player
    let moves: [Placement]
    let selected: Placement
  }

  private static func measure(_ work: () throws -> Double) rethrows -> Sample {
    let epoch = clock_gettime_nsec_np(CLOCK_REALTIME)
    let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
    let wall = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    let checksum = try work().bitPattern
    let duration = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - wall
    let consumed = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
    return Sample(start: epoch, wall: duration, cpu: consumed, checksum: checksum)
  }

  package static func run(_ records: [GameRecord], seed: UInt64) throws -> [String: Sample] {
    var frames = [Frame]()
    for record in records {
      var board = Position()
      for move in record.moves {
        let moves = board.placements()
        guard let player = board.turn, let selected = moves.first(where: { $0.move == move })
        else { throw RuleViolation.gameOver }
        frames.append(Frame(board: board, mover: player, moves: moves, selected: selected))
        try board.play(move)
      }
      guard board.isFinished else { throw RuleViolation.gameOver }
    }
    var result = [String: Sample]()
    result["moves"] = measure {
      var sum = 0.0
      for _ in 0..<16 {
        for frame in frames { sum += Double(frame.board.placements().count) }
      }
      return sum
    }
    result["evaluation"] = measure {
      var sum = 0.0
      for _ in 0..<3 {
        for frame in frames {
          let field = Territory(frame.board, for: frame.mover)
          for move in frame.moves { sum += field.value(of: move) }
        }
      }
      return sum
    }
    result["encoding"] = measure {
      var sum = 0.0
      for round in 0..<4 {
        for frame in frames {
          let input = PositionFeatures(frame.board, perspective: BoardPerspective(frame.mover))
          sum += Double(input.cells[round]) + Double(input.context[51])
        }
      }
      return sum
    }
    result["rollout"] = try measure {
      var sum = 0.0
      for i in stride(from: 0, to: frames.count, by: 12) {
        let frame = frames[i]
        var engine = Playout(player: frame.mover, limit: SearchLimit(deadline: nil))
        sum += try engine.value(
          after: frame.selected, in: frame.board, seed: seed &+ UInt64(i), principal: false)
      }
      return sum
    }
    return result
  }
}
