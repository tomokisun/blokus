import KadoRules
import SwiftUI
import Testing

@testable import Kado

@MainActor
struct BoardArtworkTests {
  @Test func settledTilesReuseTheSameImageUntilAppearanceOrSessionChanges() throws {
    let artwork = BoardArtwork()
    let facing = Piece.l4.initialOrientation
    let day = BoardArtwork.Finish(scheme: .light, contrast: .standard, scale: 3)
    let night = BoardArtwork.Finish(scheme: .dark, contrast: .standard, scale: 3)
    let strong = BoardArtwork.Finish(scheme: .dark, contrast: .increased, scale: 3)
    let blue = try #require(artwork.image(facing, for: .blue, finish: day))
    let yellow = try #require(artwork.image(facing, for: .yellow, finish: day))
    #expect(blue !== yellow)
    #expect(artwork.image(facing, for: .blue, finish: day) === blue)
    let turned = try #require(artwork.image(facing.rotatedClockwise(), for: .blue, finish: day))
    #expect(turned.width == blue.height)
    #expect(turned.height == blue.width)
    #expect(turned.width != blue.width)
    let dark = try #require(artwork.image(facing, for: .blue, finish: night))
    let contrast = try #require(artwork.image(facing, for: .blue, finish: strong))
    #expect(dark !== blue)
    #expect(contrast !== dark)
    artwork.clear()
    #expect(artwork.image(facing, for: .blue, finish: strong) !== contrast)
  }
}
