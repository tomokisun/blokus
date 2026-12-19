import KadoRules
import SwiftUI
import Testing

@testable import Kado

@MainActor
struct BoardArtworkTests {
  @Test func candidatesWithoutMarksKeepTheSameBoundsButUseSeparateInk() throws {
    let regular = BoardArtwork()
    let alternatives = BoardArtwork(marked: false)
    let facing = Piece.v5.initialOrientation
    let day = BoardArtwork.Finish(scheme: .light, contrast: .standard, scale: 3)
    let leader = try #require(regular.image(facing, for: .yellow, finish: day))
    let other = try #require(alternatives.image(facing, for: .yellow, finish: day))
    #expect(leader.width == other.width)
    #expect(leader.height == other.height)
    let a = try #require(leader.dataProvider?.data)
    let b = try #require(other.dataProvider?.data)
    #expect(!CFEqual(a, b))
    #expect(regular.image(facing, for: .yellow, finish: day) === leader)
    #expect(alternatives.image(facing, for: .yellow, finish: day) === other)
  }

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
