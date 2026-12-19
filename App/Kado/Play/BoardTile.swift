import KadoRules
import SwiftUI

@MainActor @Observable
final class BoardArtwork {
  struct Finish: Equatable {
    let scheme: ColorScheme
    let contrast: ColorSchemeContrast
    let scale: CGFloat
  }

  private struct Key: Hashable {
    let orientation: Orientation
    let player: Player
  }

  static let step: CGFloat = 24
  static let border: CGFloat = 4
  private let marked: Bool

  init(marked: Bool = true) {
    self.marked = marked
  }

  static func margin(for unit: CGFloat) -> CGFloat {
    border * unit / step
  }

  @ObservationIgnored private var finish: Finish?
  @ObservationIgnored private var images = [Key: CGImage]()

  func clear() { images.removeAll() }

  func image(_ orientation: Orientation, for player: Player, finish: Finish) -> CGImage? {
    if self.finish != finish {
      clear()
      self.finish = finish
    }
    let key = Key(orientation: orientation, player: player)
    if let image = images[key] { return image }
    #if DEBUG
      let interval = TurnSignposts.begin("Raster")
      defer { interval?.end() }
    #endif
    let tile = PieceTile(
      orientation: orientation, player: player, unit: Self.step, mark: marked,
      increasedContrast: finish.contrast == .increased
    )
    .padding(Self.border)
    .environment(\.colorScheme, finish.scheme)
    .environment(\.displayScale, finish.scale)
    let renderer = ImageRenderer(content: tile)
    renderer.scale = finish.scale * 1.25
    let result = renderer.cgImage
    images[key] = result
    return result
  }

  func prepare(_ history: [Ply], finish: Finish) async {
    let remaining = history.filter {
      self.finish != finish
        || images[Key(orientation: $0.move.orientation, player: $0.player)] == nil
    }
    guard !remaining.isEmpty else { return }
    let clock = DisplayPulses()
    defer { clock.stop() }
    var frames = clock.start().makeAsyncIterator()
    for ply in remaining {
      guard await frames.next() != nil, !Task.isCancelled else { return }
      _ = image(ply.move.orientation, for: ply.player, finish: finish)
    }
  }
}

struct BoardMaterial: DynamicProperty {
  @Environment(BoardArtwork.self) var artwork
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.displayScale) private var scale

  var finish: BoardArtwork.Finish {
    .init(scheme: scheme, contrast: contrast, scale: scale)
  }
}
