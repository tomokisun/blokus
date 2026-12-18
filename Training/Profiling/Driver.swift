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
    let wall: UInt64
    let cpu: UInt64
    let decisions: Int
    let stream: [Progress]
  }

  static func run(_ args: [String]) async throws {
    let kind = args[0]
    let threads = Int(args[1])!
    let games = Int(args[2])!
    let seed = UInt64(args[3])!
    let step = Int(args[4])!
    let resume = URL(fileURLWithPath: args[5])
    let offsets = (0..<games).map {
      Progress(index: $0, recorded: GameRecord(), work: Array(repeating: 0, count: 7))
    }
    let inputs = FileManager.default.fileExists(atPath: resume.path)
      ? try JSONDecoder().decode([Progress].self, from: Data(contentsOf: resume)) : offsets
    _ = Position().legalMoves()
    @Sendable func race() async throws -> Result {
      let clock = ContinuousClock.now
      let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
      let updated = try await withThrowingTaskGroup(of: [Progress].self) { group in
        for worker in 0..<threads {
          group.addTask {
            var part: [Progress] = []
            for i in stride(from: worker, to: games, by: threads) {
              var current = inputs[i]
              var random = RandomStream(seed: seed &+ UInt64(i))
              for _ in current.recorded.moves { _ = random.next() }
              var game = try Game(record: current.recorded)
              let first = kind == "search" ? 23 : 27
              let limit = current.recorded.moves.count + step
              #if X1_METERS
                let meter = PhaseMeter()
              #endif
              while let mover = game.position.turn, game.record.moves.count < limit {
                let level = Level(rawValue: first + ((i + mover.rawValue) % 2))!
                let opponent = Opponent(level: level)
                let ticket = random.next()
                #if X1_METERS
                  let board = game.position
                  let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                  let answer = try await PhaseMeter.$current.withValue(meter) {
                    try await opponent.teachingMove(in: board, seed: ticket)
                  }
                  current.work[6] += clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start
                #else
                  let answer = try await opponent.teachingMove(in: game.position, seed: ticket)
                #endif
                guard let answer else { throw ExportError.missingDecision }
                try game.play(answer)
              }
              #if X1_METERS
                let deltas = meter.read()
                for index in deltas.indices { current.work[index] += deltas[index] }
              #endif
              current.recorded = game.record
              part.append(current)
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
      let decisions = zip(inputs, updated).reduce(0) {
        $0 + $1.1.recorded.moves.count - $1.0.recorded.moves.count
      }
      return Result(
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
