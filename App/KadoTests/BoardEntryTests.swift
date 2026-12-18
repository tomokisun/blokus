import Foundation
import Testing

@testable import Kado

@MainActor
struct BoardEntryTests {
  @Test func theStartCapsuleUsesScreenCoordinatesEvenWhenTheBoardHasSafeAreaInsets() {
    let entry = BoardEntry(source: .play, origin: .init(x: 20, y: 700, width: 360, height: 60))
    let screen = CGRect(x: 0, y: 58, width: 400, height: 780)
    let board = CGRect(x: 20, y: 80, width: 360, height: 360)
    #expect(entry.translation(to: board, in: screen) == CGSize(width: 0, height: 412))
    #expect(entry.lightsCorners)
    let saved = BoardEntry(source: .resume, origin: entry.origin)
    #expect(saved.grows && !saved.lightsCorners)
  }

  @Test func interruptingTheClearKeepsTheResultAndOnlyOneRematchIsDealt() async throws {
    let model = GameModel(store: .temporary, seed: 117, paced: false) { position, _, _ in
      position.legalMoves().first
    }
    model.play(from: CGRect(x: 22, y: 505, width: 300, height: 58))
    #expect(model.entrance?.source == .play)
    model.resign()
    let old = model.match?.id
    let table = model.nextTable
    model.playAgain()
    #expect(model.clearing)
    model.setActive(false)
    #expect(!model.clearing && model.match?.id == old)
    model.setActive(true)
    model.playAgain()
    model.playAgain()
    try await Task.sleep(for: Rhythm.clearing + .milliseconds(80))
    await model.waitForTurns()
    #expect(model.entrance?.source == .again)
    #expect(model.match?.table == table)
    #expect(model.match?.id != old)
    #expect(model.humanTurn && !model.clearing)
    #expect(model.profile.gamesPlayed == 1)
    model.home()
  }
}
