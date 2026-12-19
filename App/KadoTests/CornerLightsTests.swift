import KadoRules
import SwiftUI
import Testing

@testable import Kado

@MainActor
struct CornerLightsTests {
  private func center(_ cell: Cell) -> CGPoint {
    CGPoint(x: CGFloat(cell.column) * 20 + 10, y: CGFloat(cell.row) * 20 + 10)
  }

  @Test func onlyNewCornersFadeAndSurvivingLightsKeepTheirIdentity() throws {
    var game = Game()
    try game.play(try #require(game.position.legalMoves().first { $0.piece == .v5 }))
    let slots = game.position[.blue].openCorners
    let board = CALayer()
    let lights = CornerLights()
    func display(_ open: CellSet?, arriving: Bool) {
      lights.update(
        open, in: board, player: .blue, unit: 20, increased: false,
        traits: .current, arriving: arriving)
    }
    display(slots, arriving: false)
    let initial = try #require(board.sublayers)
    #expect(initial.count == slots.count)
    #expect(initial.allSatisfy { $0.animation(forKey: "fade") == nil && $0.opacity == 0.7 })
    for _ in 0..<3 {
      try game.play(try #require(game.position.legalMoves().first { $0.piece == .monomino }))
    }
    try game.play(try #require(game.position.legalMoves().first { $0.piece == .monomino }))
    let next = game.position[.blue].openCorners
    display(next, arriving: true)
    let active = try #require(board.sublayers)
    #expect(active.count == next.count)
    #expect(next.contains { !slots.contains($0) })
    #expect(next.contains { slots.contains($0) })
    for cell in next {
      let light = try #require(active.first { $0.position == center(cell) })
      if slots.contains(cell) {
        #expect(initial.contains { $0 === light })
      } else {
        let fade = try #require(light.animation(forKey: "fade") as? CABasicAnimation)
        #expect(fade.duration == Rhythm.shortFadeSeconds)
        #expect(fade.fillMode == .backwards)
      }
    }
    display(nil, arriving: false)
    #expect(board.sublayers?.isEmpty != false)
  }

  @Test func increasedContrastKeepsEveryCornerCenteredAndOpaque() throws {
    let board = CALayer()
    let lights = CornerLights()
    lights.update(
      Position()[.red].openCorners, in: board, player: .red, unit: 20,
      increased: true, traits: .current, arriving: false)
    let lamp = try #require(board.sublayers?.first)
    #expect(lamp.position == center(Player.red.start))
    #expect(lamp.bounds.width > 20 * 0.26)
    #expect(lamp.opacity == 1)
    lights.clear()
    #expect(lamp.superlayer == nil)
  }
}
