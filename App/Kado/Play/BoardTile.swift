import KadoRules
import SwiftUI

struct BoardTile: View {
  let orientation: Orientation
  let player: Player
  let unit: CGFloat
  let outlined: Bool
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.displayScale) private var scale
  @State private var image = Raster()

  var body: some View {
    let art = Artwork(
      orientation: orientation, player: player, scheme: scheme, contrast: contrast, scale: scale)
    Group {
      if let raster = image.render(art) {
        let margin = Artwork.border * unit / Artwork.step
        Image(decorative: raster, scale: scale)
          .resizable()
          .frame(
            width: unit * CGFloat(orientation.width) + margin * 2,
            height: unit * CGFloat(orientation.height) + margin * 2
          )
          .padding(-margin)
      } else {
        PieceTile(orientation: orientation, player: player, unit: unit)
      }
    }
    .overlay {
      if outlined {
        TileShape.piece(orientation, unit: unit)
          .stroke(.white.opacity(0.98), lineWidth: min(2, unit * 0.085))
          .shadow(color: player.pigment.opacity(0.84), radius: 2)
      }
    }
  }

  private struct Artwork: Equatable {
    static let step: CGFloat = 24
    static let border: CGFloat = 4
    let orientation: Orientation
    let player: Player
    let scheme: ColorScheme
    let contrast: ColorSchemeContrast
    let scale: CGFloat
  }

  @MainActor
  private final class Raster {
    private var last: Artwork?
    private var result: CGImage?

    func render(_ art: Artwork) -> CGImage? {
      if last == art { return result }
      let tile = PieceTile(
        orientation: art.orientation, player: art.player, unit: Artwork.step,
        increasedContrast: art.contrast == .increased
      )
      .padding(Artwork.border)
      .environment(\.colorScheme, art.scheme)
      .environment(\.displayScale, art.scale)
      let renderer = ImageRenderer(content: tile)
      renderer.scale = art.scale * 1.25
      result = renderer.cgImage
      last = art
      return result
    }
  }
}
