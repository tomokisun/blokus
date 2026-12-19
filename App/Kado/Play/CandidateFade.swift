import KadoRules
import SwiftUI

struct CandidateFade: UIViewRepresentable {
  let items: [CandidateDisplay]
  let player: Player
  let rival: Bool
  let unit: CGFloat
  private let material = BoardMaterial()

  func makeUIView(context: Context) -> CandidateLayers { CandidateLayers() }

  func updateUIView(_ view: CandidateLayers, context: Context) {
    view.update(items, player: player, rival: rival, unit: unit, finish: material.finish)
  }
}

final class CandidateLayers: UIView {
  private struct Stamp: Hashable {
    let move: Move
    let rank: Int
    let resolving: Bool

    init(_ item: CandidateDisplay) {
      move = item.move
      rank = item.id
      resolving = item.resolving
    }
  }

  private var stamps: [Stamp: CALayer] = [:]
  private struct Style: Equatable {
    let player: Player
    let rival: Bool
    let unit: CGFloat
    let finish: BoardArtwork.Finish
  }
  private var style: Style?

  func update(
    _ items: [CandidateDisplay], player: Player, rival: Bool, unit: CGFloat,
    finish: BoardArtwork.Finish
  ) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    let next = Style(player: player, rival: rival, unit: unit, finish: finish)
    if style != next {
      style = next
      for stamp in layer.sublayers ?? [] { stamp.removeFromSuperlayer() }
      stamps = [:]
    }
    for (key, stamp) in stamps where !items.contains(where: { Stamp($0) == key }) {
      CATransaction.begin()
      CATransaction.setCompletionBlock { stamp.removeFromSuperlayer() }
      stamp.fade(to: 0)
      CATransaction.commit()
      stamps[key] = nil
    }
    for item in items {
      let key = Stamp(item)
      if let stamp = stamps[key] {
        if stamp.opacity != Float(item.opacity) { stamp.fade(to: Float(item.opacity)) }
        continue
      }
      let tile = CandidateTile(
        item: item, player: player, rival: rival, unit: unit,
        increasedContrast: finish.contrast == .increased)
      let padding = unit * BoardArtwork.border / BoardArtwork.step
      let renderer = ImageRenderer(
        content: tile.padding(padding)
          .environment(\.colorScheme, finish.scheme)
          .environment(\.displayScale, finish.scale))
      renderer.scale = finish.scale
      guard let image = renderer.cgImage else { continue }

      let stamp = CALayer()
      let origin = item.move.origin
      let facing = item.move.orientation
      stamp.frame = CGRect(
        x: CGFloat(origin.column) * unit, y: CGFloat(origin.row) * unit,
        width: CGFloat(facing.width) * unit, height: CGFloat(facing.height) * unit
      ).insetBy(dx: -padding, dy: -padding)
      stamp.contents = image
      stamp.contentsScale = finish.scale
      stamp.zPosition = -CGFloat(item.id)
      stamp.opacity = 0
      layer.addSublayer(stamp)
      stamps[key] = stamp
      stamp.fade(to: Float(item.opacity))
    }
  }
}
