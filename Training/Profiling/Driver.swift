import Darwin
import Foundation
import KadoAI
import KadoNeural
import KadoRules

enum Driver {
  struct Progress: Codable, Sendable {
    let index: Int
    var recorded: GameRecord
    var work: [UInt64]
  }

  struct Result: Codable {
    let start: UInt64
    let wall: UInt64
    let cpu: UInt64
    let decisions: Int
    let stream: [Progress]
  }

  static func run(_ args: [String]) async throws {
    guard args.count == 4, ["search", "cpu", "default"].contains(args[0]),
          let threads = Int(args[1]), (1...12).contains(threads),
          let games = Int(args[2]), games >= threads, let seed = UInt64(args[3])
    else { throw ExportError.invalidArguments }
    let kind = args[0]
    _ = Position().legalMoves()
    @Sendable func race() async throws -> Result {
      let epoch = clock_gettime_nsec_np(CLOCK_REALTIME)
      let clock = ContinuousClock.now
      let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
      let updated = try await withThrowingTaskGroup(of: [Progress].self) { group in
        for worker in 0..<threads {
          group.addTask {
            var part: [Progress] = []
            for i in stride(from: worker, to: games, by: threads) {
              #if X1_METERS
                var work = Array(repeating: UInt64(0), count: 7)
              #else
                let work = Array(repeating: UInt64(0), count: 7)
              #endif
              var random = RandomStream(seed: seed &+ UInt64(i))
              var game = Game()
              let first = kind == "search" ? 23 : 27
              #if X1_METERS
                let meter = PhaseMeter()
              #endif
              while let mover = game.position.turn {
                let level = Level(rawValue: first + ((i + mover.rawValue) % 2))!
                let opponent = Opponent(level: level)
                let ticket = random.next()
                #if X1_METERS
                  let board = game.position
                  let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                  let answer = try await PhaseMeter.$current.withValue(meter) {
                    try await opponent.teachingMove(in: board, seed: ticket)
                  }
                  work[6] += clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start
                #else
                  let answer = try await opponent.teachingMove(in: game.position, seed: ticket)
                #endif
                guard let answer else { throw ExportError.missingDecision }
                try game.play(answer)
              }
              #if X1_METERS
                let deltas = meter.read()
                for index in deltas.indices { work[index] += deltas[index] }
              #endif
              part.append(Progress(index: i, recorded: game.record, work: work))
            }
            return part
          }
        }
        var result: [Progress] = []
        for try await values in group { result += values }
        return result.sorted { $0.index < $1.index }
      }
      let elapsed = clock.duration(to: .now).components
      let cpuUsed = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
      let decisions = updated.reduce(0) { $0 + $1.recorded.moves.count }
      return Result(
        start: epoch,
        wall: UInt64(elapsed.seconds) * 1_000_000_000 + UInt64(elapsed.attoseconds / 1_000_000_000),
        cpu: cpuUsed, decisions: decisions, stream: updated)
    }
    let output: Result
    if kind == "search" {
      output = try await race()
    } else {
      let model = try await KadoNetwork.prewarm(cpuOnly: kind == "cpu", parallelism: threads)
      output = try await model.withOpponents(parallelism: threads) { try await race() }
    }
    try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(output))
  }
}
