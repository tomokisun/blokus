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
    @Test func visibleLongSearchesKeepTheirDecisionOnABoardWithOverEightHundredMoves() async throws
    {
      var game = Position()
      for index in [22, 50, 50, 50, 107, 193, 136, 100, 183, 335, 519, 456, 512, 630, 477, 430] {
        let legal = game.legalMoves()
        try #require(legal.indices.contains(index))
        try game.play(legal[index])
      }
      let position = game
      try #require(position.legalMoves().count > 800)
      let network = try await KadoNetwork.prewarm()
      try await network.withOpponents(parallelism: 1) {
        for level in Level.allCases where level.isLongThink {
          let agent = Opponent(level: level)
          let start = ContinuousClock.now
          let choice = try #require(try await agent.chooseMove(in: position, seed: 221))
          let elapsed = start.duration(to: .now)
          #expect(elapsed * 4 <= .seconds(10))
          #expect(position.isLegal(choice))
          var decisions = 0
          var previews = 0
          var progress = 0.0
          let observed = ContinuousClock.now
          for try await event in agent.thinking(in: position, seed: 221) {
            #expect(event.progress >= progress)
            progress = event.progress
            switch event {
            case .snapshot(let snapshot):
              previews += 1
              #expect(snapshot.candidates.allSatisfy { position.isLegal($0.move) })
            case .decision(let final):
              decisions += 1
              #expect(choice == final)
            }
          }
          let duration = observed.duration(to: .now)
          #expect(duration * 4 <= .seconds(10))
          #expect(decisions == 1)
          #expect(previews > 0)
          print("open board", level.rawValue, "direct", elapsed, "observed", duration)
        }
      }
    }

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
