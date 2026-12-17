import Foundation
import KadoNeural
import KadoRules
import Testing

@testable import KadoAI

struct NeuralOpponentTests {
  private struct Reference: Decodable {
    let record: GameRecord
  }

  private func game() throws -> GameRecord {
    let url = try #require(Bundle.module.url(forResource: "Reference", withExtension: "json"))
    let references = try JSONDecoder().decode([Reference].self, from: Data(contentsOf: url))
    return try #require(references.first?.record)
  }

  @Test func theBundledNetworkProducesLegalMovesAndStopsAtGameEnd() async throws {
    let network = try await KadoNetwork.prewarm()
    let record = try game()
    let end = try record.replay()
    try #require(end.isFinished)
    for level in NeuralLevel.allCases {
      let opponent = NeuralOpponent(level: level, evaluator: network)
      for ply in [0, 17, 34, 51, record.moves.count - 1] {
        let position = try GameRecord(moves: Array(record.moves.prefix(ply))).replay()
        let move = try #require(try await opponent.chooseMove(in: position, seed: 354))
        #expect(position.isLegal(move))
      }
      #expect(try await opponent.chooseMove(in: end, seed: 123) == nil)
    }
  }

  @Test func fixedBudgetsRepeatTheSameChoiceForASeed() async throws {
    let network = try await KadoNetwork.prewarm()
    let record = try game()
    #if DEBUG
      let plies = [3, record.moves.count - 7]
    #else
      let plies = [3, 18, 31, 45, 57, record.moves.count - 7]
    #endif
    for level in NeuralLevel.allCases {
      let opponent = NeuralOpponent(level: level, evaluator: network)
      for ply in plies {
        let position = try GameRecord(moves: Array(record.moves.prefix(ply))).replay()
        let limit = SearchLimit(deadline: nil)
        let selected = try await opponent.chooseMove(in: position, seed: 99, limit: limit)
        let repeated = try await opponent.chooseMove(in: position, seed: 99, limit: limit)
        #expect(repeated == selected)
        #expect(position.isLegal(try #require(selected)))
      }
    }
  }

  #if !DEBUG
    @Test func warmDecisionsMeetTheWallClockLimitThroughoutARecordedGame() async throws {
      let network = try await KadoNetwork.prewarm()
      let record = try game()
      try await InferenceSession.withSession(using: network, parallelism: 1) { session in
        for level in NeuralLevel.allCases {
          let opponent = NeuralOpponent(level: level, evaluator: session)
          for ply in stride(from: 0, to: record.moves.count, by: 3) {
            let position = try GameRecord(moves: Array(record.moves.prefix(ply))).replay()
            let start = ContinuousClock.now
            let move = try await opponent.chooseMove(in: position, seed: UInt64(100 + ply))
            let elapsed = start.duration(to: .now)
            #expect(elapsed <= .milliseconds(350), "\(level), ply \(ply)")
            #expect(position.isLegal(try #require(move)))
          }
        }
      }
    }
  #endif
}
