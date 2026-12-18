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
}
