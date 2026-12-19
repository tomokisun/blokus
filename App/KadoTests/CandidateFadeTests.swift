import KadoRules
import SwiftUI
import Testing

@testable import Kado

@MainActor
struct CandidateFadeTests {
  private let day = BoardArtwork.Finish(scheme: .light, contrast: .standard, scale: 2)

  @Test func reducingMotionChangesStrengthInPlaceAndCrossfadesToANewSquare() throws {
    let view = CandidateLayers()
    let artwork = BoardArtwork()
    let choices = Position().legalMoves()
    let move = try #require(choices.first { $0.piece == .l5 })
    let next = try #require(choices.first { $0.piece == .monomino })

    func render(_ item: CandidateDisplay) {
      view.update([item], player: .blue, rival: true, unit: 20, finish: day, artwork: artwork)
    }

    render(CandidateDisplay(id: 0, move: move, opacity: 0.54, resolving: false))
    let initial = try #require(view.layer.sublayers?.first)
    let expected = try #require(artwork.image(move.orientation, for: .blue, finish: day))
    #expect((initial.contents as AnyObject?) === expected)
    #expect(initial.sublayers?.first is CAShapeLayer)
    #expect(initial.sublayers?.count == 2)
    #expect(initial.sublayers?.last?.contents != nil)
    #expect(initial.animation(forKey: "fade") != nil)
    render(CandidateDisplay(id: 0, move: move, opacity: 0.33, resolving: false))
    #expect(view.layer.sublayers?.count == 1)
    #expect(view.layer.sublayers?.first === initial)
    #expect(initial.opacity == 0.33)
    render(CandidateDisplay(id: 0, move: next, opacity: 0.92, resolving: true))
    let chosen = try #require(view.layer.sublayers?.last)
    #expect(chosen !== initial)
    #expect(chosen.sublayers?.isEmpty != false)
    #expect(initial.opacity == 0)
    #expect(chosen.opacity == 0.92)
    #expect(abs(chosen.frame.midX - 10) < 0.001)
    #expect(abs(chosen.frame.midY - 390) < 0.001)
    #expect(chosen.animationKeys() == ["fade"])
    #expect(initial.animationKeys() == ["fade"])
    view.update([], player: .blue, rival: true, unit: 20, finish: day, artwork: artwork)
    #expect(chosen.opacity == 0)
  }

  @Test func aNewSeatOrAppearanceCannotKeepThePreviousCandidateArtwork() throws {
    let view = CandidateLayers()
    let artwork = BoardArtwork()
    let move = try #require(Position().legalMoves().first)
    let items = CandidateDisplay.visible(nil, choice: move)
    func render(_ player: Player, finish: BoardArtwork.Finish) throws -> CALayer {
      view.update(items, player: player, rival: false, unit: 17.5, finish: finish, artwork: artwork)
      #expect(view.layer.sublayers?.count == 1)
      let tile = try #require(view.layer.sublayers?.first)
      #expect(tile.contentsScale == finish.scale)
      return tile
    }
    let blue = try render(.blue, finish: day)
    let yellow = try render(.yellow, finish: day)
    #expect(blue !== yellow)
    let dark = try render(.yellow, finish: .init(scheme: .dark, contrast: .increased, scale: 3))
    #expect(dark !== yellow)
    view.clear()
    #expect(view.layer.sublayers?.isEmpty != false)
    #expect(dark.superlayer == nil)
    let returned = try render(.blue, finish: day)
    #expect(returned !== blue)
  }
}
