import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct ThinkingFlowTests {
  @Test func allLevelsPublishLegalPreviewsAndKeepTheDecisionWithOrWithoutAnObserver() async throws {
    var position = Position()
    for _ in 0..<3 { try position.play(try #require(position.legalMoves().last)) }
    let input = position
    for level in Level.allCases {
      let seed = UInt64(317 + level.rawValue)
      var events = [ThinkingSnapshot]()
      let observed = try await ComputerEngine.choose(in: input, level: level, seed: seed) {
        events.append($0)
      }
      let silent = try await ComputerEngine.choose(in: input, level: level, seed: seed)
      let direct = try await Opponent(level: level).chooseMove(in: input, seed: seed)
      try #require(observed == silent && observed == direct)
      #expect(!events.isEmpty)
      #expect(input.isLegal(try #require(observed)))
      var last = 0.0
      for event in events {
        #expect((1...3).contains(event.candidates.count))
        #expect(event.candidates.allSatisfy { input.isLegal($0.move) })
        #expect((last...1).contains(event.progress))
        last = event.progress
      }
    }
  }

  @Test func reportsAreRotatedToThePlayersViewAndCancelWhenTheGameCloses() async throws {
    let table = PlayerProfile().nextTable.assigning(Seating(human: .green))
    let session = GameModel(
      store: .temporary, archive: Archive(match: Match(table: table, seed: 731)))
    session.play()
    let end = ContinuousClock.now + .seconds(2)
    while session.thinkingSnapshot == nil, ContinuousClock.now < end {
      try await Task.sleep(for: .milliseconds(10))
    }
    let match = try #require(session.match)
    let thoughts = try #require(session.thinkingSnapshot)
    #expect(session.thinking == .blue)
    #expect(match.history.isEmpty)
    #expect(!thoughts.candidates.isEmpty)
    for candidate in thoughts.candidates {
      #expect(match.board.isLegal(candidate.move))
      #expect(candidate.move.cells.contains(match.perspective.screen(Player.blue.start)))
    }
    session.home()
    await session.waitForTurns()
    #expect(session.thinkingSnapshot == nil)
    #expect(session.match?.history.isEmpty == true)
  }
}
