import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct SeatedMatchTests {
  @Test(arguments: Player.allCases)
  func theDealtPlayerSeesTheirOwnOpeningAfterAllEarlierSeatsHavePlayed(_ human: Player) async throws
  {
    let table = PlayerProfile().nextTable.assigning(Seating(human: human))
    let model = GameModel(
      store: .temporary, archive: Archive(match: Match(table: table, seed: 132)), paced: false
    ) { position, _, _ in
      position.legalMoves().first
    }
    model.play()
    await model.waitForTurns()
    let start = try #require(model.match)
    #expect(start.history.map(\.player) == Array(Player.allCases.prefix(human.rawValue)))
    #expect(model.humanTurn)
    #expect(model.lesson == .start)
    #expect(start.decisions.pending.isEmpty)
    #expect(SeatStatus(human, in: start).activity == .moving)
    let shown = try #require(start.options[.l4].first)
    #expect(shown.cells.contains(Player.blue.start))
    #expect(model.place(shown))
    let placed = try #require(model.match)
    #expect(placed.game.record.moves.last?.cells.contains(human.start) == true)
    #expect(placed.history.last?.move == shown)
    #expect(placed.decisions.pending.first?.before.turn == human)
    #expect(placed.game.record.human == human)
    #expect(placed.humanState.inventory.piecesLeft == 20)
    model.home()
    let restored = try JSONDecoder().decode(Match.self, from: JSONEncoder().encode(placed))
    #expect(restored.human == human)
    #expect(restored.history == placed.history)
    #expect(restored.game == placed.game)
    #expect(restored.board == placed.board)
    #expect(restored.decisions.pending.first?.move == placed.game.record.moves.last)
  }

  @Test(arguments: Player.allCases)
  func everyResignationAndFinishBelongsToThePlayerAtTheDealtSeat(_ human: Player) throws {
    var profile = PlayerProfile()
    let table = profile.nextTable.assigning(Seating(human: human))
    var game = Match(table: table, seed: 102)
    var resignation = game
    resignation.settle(resigning: true) { $0.record(in: &profile) }
    #expect(resignation.standings == [human])
    #expect(resignation.rank(of: human) == .fourth)
    #expect(profile.lastChange?.human == human)
    #expect(profile.measuringProgress == 0)
    while !game.position.isFinished {
      let move = try #require(game.position.legalMoves().first)
      try game.play(move)
    }
    let stopped = game.humanExit
    game.settle { $0.record(in: &profile) }
    let scores = try #require(game.position.finalScores)
    #expect(profile.lastChange?.placement == scores.place(of: human))
    #expect(profile.lastChange?.human == human)
    #expect(game.rank(of: human) == scores.place(of: human))
    #expect(game.decisions.pending.count == game.history.count { $0.player == human })
    #expect(game.humanState.inventory == game.position[human].inventory)
    let restored = try JSONDecoder().decode(Match.self, from: JSONEncoder().encode(game))
    #expect(restored.humanExit == stopped)
    #expect(restored.board == game.board)
    #expect(restored.history == game.history)
  }
}
