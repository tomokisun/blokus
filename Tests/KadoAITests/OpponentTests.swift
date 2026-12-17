import KadoAI
import KadoRules
import Testing

struct OpponentTests {
  @Test func seededDecisionsAreRepeatableAndLegalForEverySeatUntilTheGameEnds() async throws {
    var position = Position()
    var decision = 0
    while position.turn != nil {
      let opponent = Opponent(level: Level.allCases[decision % 20])
      let seed = UInt64(decision)
      let move = try #require(try await opponent.chooseMove(in: position, seed: seed))
      let repeated = try await opponent.chooseMove(in: position, seed: seed)
      #expect(repeated == move)
      #expect(position.isLegal(move))
      try position.play(move)
      decision += 1
    }
    #expect(decision >= 20)
    let ended = try await Opponent(level: .strongest).chooseMove(in: position, seed: 0)
    #expect(ended == nil)
  }

  @Test func cancellingARequestDoesNotProduceAPlacement() async {
    let request = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await Opponent(level: .strongest).chooseMove(in: Position(), seed: 0)
    }
    await #expect(throws: CancellationError.self) { try await request.value }
  }
}
