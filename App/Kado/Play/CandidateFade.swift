import KadoRules
import SwiftUI

struct CandidateFade: UIViewRepresentable {
  let items: [CandidateDisplay]
  let player: Player?
  let rival: Bool
  let unit: CGFloat
  private let material = BoardMaterial()

  func makeUIView(context: Context) -> CandidateLayers { CandidateLayers() }

  func updateUIView(_ view: CandidateLayers, context: Context) {
    guard let player else { return view.clear() }
    view.update(
      items, player: player, rival: rival, unit: unit, finish: material.finish,
      artwork: material.artwork)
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

  private struct Style: Equatable {
    let player: Player
    let rival: Bool
    let unit: CGFloat
    let finish: BoardArtwork.Finish
  }
  private var style: Style?
  private let alternatives = BoardArtwork(marked: false)
  private var stamps: [Stamp: CALayer] = [:]

  func clear() {
    guard style != nil else { return }
    for stamp in layer.sublayers ?? [] { stamp.removeFromSuperlayer() }
    stamps.removeAll(keepingCapacity: true)
    style = nil
  }

  func update(
    _ items: [CandidateDisplay], player: Player, rival: Bool, unit: CGFloat,
    finish: BoardArtwork.Finish, artwork: BoardArtwork
  ) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    let next = Style(player: player, rival: rival, unit: unit, finish: finish)
    if style != next {
      clear()
      style = next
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
      let palette = item.id == 0 ? artwork : alternatives
      let facing = item.move.orientation
      guard let image = palette.image(facing, for: player, finish: finish) else { continue }
      let padding = BoardArtwork.margin(for: unit)
      let stamp = CALayer()
      let origin = item.move.origin
      stamp.frame = CGRect(
        x: CGFloat(origin.column) * unit, y: CGFloat(origin.row) * unit,
        width: CGFloat(facing.width) * unit, height: CGFloat(facing.height) * unit
      ).insetBy(dx: -padding, dy: -padding)
      stamp.contents = image
      stamp.contentsScale = finish.scale
      if !item.resolving {
        let rim = CAShapeLayer()
        rim.frame = stamp.bounds.insetBy(dx: padding, dy: padding)
        rim.contentsScale = finish.scale
        rim.path = TileShape.piece(facing, unit: unit).path(in: rim.bounds).cgPath
        rim.fillColor = nil
        rim.strokeColor = UIColor(player.accent).resolvedColor(with: traitCollection).cgColor
        rim.lineWidth = CandidateDisplay.lineWidth(for: unit)
        stamp.addSublayer(rim)
        if item.id == 0 && rival,
          let badge = RivalMark(unit: unit).badge(in: rim.frame, traits: traitCollection)
        {
          stamp.addSublayer(badge)
        }
      }
      stamp.zPosition = -CGFloat(item.id)
      stamp.opacity = 0
      layer.addSublayer(stamp)
      stamps[key] = stamp
      stamp.fade(to: Float(item.opacity))
    }
  }
}
