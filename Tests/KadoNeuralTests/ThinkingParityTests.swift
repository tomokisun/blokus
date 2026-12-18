import Foundation
import KadoNeural
import KadoRules
import Testing

@testable import KadoAI

extension ActivationTests {
  private struct Example: Decodable {
    let record: GameRecord
  }

  @Test func reportingDoesNotChangeTheActualNeuralSearchOrItsSeed() async throws {
    let url = try #require(Bundle.module.url(forResource: "Reference", withExtension: "json"))
    let record = try #require(
      try JSONDecoder().decode([Example].self, from: Data(contentsOf: url)).first?.record)
    let model = try await KadoNetwork.prewarm()
    try await model.withOpponents(parallelism: 1) {
      try await Opponent.$offlineSkillCalibration.withValue(true) {
        for level in Level.allCases where level > .strongestSearch {
          let opponent = Opponent(level: level)
          #if DEBUG
            let plies = [3, record.moves.count - 8]
          #else
            let plies = [3, 18, 32, 47, 55]
          #endif
          for ply in plies {
            let position = try GameRecord(moves: Array(record.moves.prefix(ply))).replay()
            let seed = UInt64(ply * 581)
            let expected = try #require(try await opponent.chooseMove(in: position, seed: seed))
            var final: Move?
            for try await event in opponent.thinking(in: position, seed: seed) {
              switch event {
              case .snapshot(let snapshot):
                #expect(snapshot.candidates.allSatisfy { position.isLegal($0.move) })
              case .decision(let move):
                final = move
              }
            }
            #expect(expected == final)
          }
        }
      }
    }
  }

  #if !DEBUG
    @Test func longSearchesCompleteLegalTurnsWithinThePhoneAllowanceOnBothBackends() async throws {
      let url = try #require(Bundle.module.url(forResource: "Reference", withExtension: "json"))
      let games = try JSONDecoder().decode([Example].self, from: Data(contentsOf: url))
      let corpus = try games.flatMap { example in
        try [9, 22, 35, 48, 60].map { ply in
          try GameRecord(moves: Array(example.record.moves.prefix(ply))).replay()
        }
      }
      for cpuOnly in [false, true] {
        let network = try await KadoNetwork.prewarm(cpuOnly: cpuOnly)
        try await network.withOpponents(parallelism: 1) {
          for level in Level.allCases where level.isLongThink {
            let agent = Opponent(level: level)
            for (index, position) in corpus.enumerated() {
              let start = ContinuousClock.now
              let move = try await agent.chooseMove(in: position, seed: UInt64(index + 129))
              let duration = start.duration(to: .now)
              #expect(position.isLegal(try #require(move)))
              #expect(duration * 4 <= .seconds(10))
            }
          }
        }
      }
    }
  #endif
}
