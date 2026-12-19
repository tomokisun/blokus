import KadoRules
import SwiftUI

struct HistoryLayer: View, Equatable {
  let moves: [Ply]
  let human: Player
  let unit: CGFloat
  let animatedFrom: Int
  let speed: ComputerSpeed
  var clearing = false
  var hints: CellSet?

  var body: some View {
    PlayedPieces(history: self)
      .frame(width: unit * 20, height: unit * 20)
      .accessibilityHidden(true)
      .allowsHitTesting(false)
  }
}

private struct PlayedPieces: UIViewRepresentable {
  let history: HistoryLayer
  @Environment(\.reduceGameMotion) private var reduced
  private let material = BoardMaterial()

  func makeUIView(context: Context) -> PiecesView {
    PiecesView()
  }

  func updateUIView(_ view: PiecesView, context: Context) {
    view.update(history, artwork: material.artwork, finish: material.finish, reduced: reduced)
  }
}

final class PiecesView: UIView {
  private let corners = CornerLights()
  private var drawn: [Ply] = []
  private var stamps: [CALayer] = []
  private var outline: CALayer?
  private var finish: BoardArtwork.Finish?
  private var unit = CGFloat.zero
  private var clearing = false

  func update(
    _ history: HistoryLayer, artwork: BoardArtwork, finish: BoardArtwork.Finish, reduced: Bool
  ) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let moves = history.moves
    let newFrom = max(history.animatedFrom, drawn.count)
    if self.finish != finish || unit != history.unit || !moves.starts(with: drawn) {
      self.finish = finish
      unit = history.unit
      corners.clear()
      for stamp in stamps { stamp.removeFromSuperlayer() }
      stamps.removeAll(keepingCapacity: true)
      outline = nil
      drawn = []
      clearing = false
    }
    for ply in moves.dropFirst(drawn.count) {
      let tile = makeTile(ply, artwork: artwork, finish: finish)
      layer.addSublayer(tile)
      stamps.append(tile)
      guard ply.id == moves.last?.id else { continue }
      if let outline {
        CATransaction.begin()
        CATransaction.setCompletionBlock { outline.removeFromSuperlayer() }
        outline.fade(to: 0)
        CATransaction.commit()
      }
      let contour = outlineLatest(ply, on: tile, scale: finish.scale)
      if ply.id >= newFrom {
        #if DEBUG
          MotionTrace.current?.mark(
            "settle", .settle, detail: "\(ply.id) \(ply.player) \(ply.move.piece)")
        #endif
        let human = ply.player == history.human
        let motion: Motion = !human && history.speed == .fast ? .touch : .settle
        tile.land(motion: motion, unit: unit, reduced: reduced, human: human)
        tile.ripple(
          facing: ply.move.orientation, unit: unit, contour: contour, human: human, reduced: reduced
        )
      }
    }
    corners.update(
      history.hints, in: layer, player: history.human, unit: unit,
      increased: finish.contrast == .increased, traits: traitCollection,
      arriving: newFrom < moves.count && moves.last?.player == history.human)
    drawn = moves
    if clearing != history.clearing {
      clearing = history.clearing
      for (ply, tile) in zip(moves, stamps) {
        let delay = clearing && !reduced ? Rhythm.clearDelay(for: ply.move.origin) : 0
        tile.fade(to: clearing ? 0 : 1, delay: delay)
      }
    }
  }

  private func makeTile(_ ply: Ply, artwork: BoardArtwork, finish: BoardArtwork.Finish) -> CALayer {
    let facing = ply.move.orientation
    let tile = CALayer()
    tile.contentsScale = finish.scale
    tile.frame = CGRect(
      x: CGFloat(ply.move.origin.column) * unit, y: CGFloat(ply.move.origin.row) * unit,
      width: CGFloat(facing.width) * unit, height: CGFloat(facing.height) * unit)
    if let stamp = artwork.image(facing, for: ply.player, finish: finish) {
      let margin = BoardArtwork.margin(for: unit)
      let image = CALayer()
      image.frame = tile.bounds.insetBy(dx: -margin, dy: -margin)
      image.contents = stamp
      tile.addSublayer(image)
    } else {
      let fallback = CAShapeLayer()
      fallback.path = TileShape.piece(facing, unit: unit).path(in: tile.bounds).cgPath
      fallback.fillColor = UIColor(ply.player.pigment).resolvedColor(with: traitCollection).cgColor
      tile.addSublayer(fallback)
    }
    return tile
  }

  private func outlineLatest(_ ply: Ply, on tile: CALayer, scale: CGFloat) -> CGPath {
    let contour = TileShape.piece(ply.move.orientation, unit: unit).path(in: tile.bounds).cgPath
    let ring = CAShapeLayer()
    ring.frame = tile.bounds
    ring.path = contour
    ring.contentsScale = scale
    ring.fillColor = nil
    ring.lineWidth = min(2, unit * 0.085)
    ring.strokeColor = UIColor.white.withAlphaComponent(0.98).cgColor
    ring.shadowColor = UIColor(ply.player.pigment).resolvedColor(with: traitCollection).cgColor
    ring.shadowOffset = .zero
    ring.shadowOpacity = 0.84
    ring.shadowRadius = 2
    tile.addSublayer(ring)
    outline = ring
    return contour
  }
}

extension CALayer {
  func fade(to target: Float, delay: Double = 0, duration: Double = Motion.dissolve.seconds) {
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = presentation()?.opacity ?? opacity
    fade.toValue = target
    fade.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
    fade.fillMode = .backwards
    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    fade.duration = duration
    opacity = target
    add(fade, forKey: "fade")
  }

  fileprivate func land(motion: Motion, unit: CGFloat, reduced: Bool, human: Bool) {
    opacity = reduced && human ? 0.45 : 0.88
    fade(to: 1)
    guard !reduced else { return }
    let spring = Spring(duration: motion.seconds, bounce: motion.bounce ?? 0)
    let settle = CAKeyframeAnimation(keyPath: "transform")
    settle.duration = motion.seconds
    settle.values = (0...40).map { index in
      let elapsed = motion.seconds * Double(index) / 40
      let time = min(1, max(0, spring.value(target: 1.0, time: elapsed)))
      let pressure = sin(.pi * time) * (1 - time)
      var transform = CATransform3DMakeScale(
        0.98 + 0.02 * time + 0.09 * pressure, 1 - 0.13 * pressure, 1)
      transform.m42 = -unit * 0.17 * pow(1 - time, 4)
      return NSValue(caTransform3D: transform)
    }
    add(settle, forKey: "settle")
  }

  fileprivate func ripple(
    facing: Orientation, unit: CGFloat, contour: CGPath, human: Bool, reduced: Bool
  ) {
    let center = TileGeometry.all[facing]!.center
    func distance(_ cell: Cell) -> Int {
      abs(cell.column - center.column) + abs(cell.row - center.row)
    }
    let wave = CALayer()
    wave.frame = bounds
    let clip = CAShapeLayer()
    clip.contentsScale = contentsScale
    clip.frame = bounds
    clip.path = contour
    wave.mask = clip
    addSublayer(wave)
    let now = convertTime(CACurrentMediaTime(), from: nil)
    CATransaction.begin()
    CATransaction.setCompletionBlock { wave.removeFromSuperlayer() }
    for (index, cell) in facing.cells.sorted(by: { distance($0) < distance($1) }).enumerated() {
      let light = CALayer()
      light.frame = CGRect(
        x: CGFloat(cell.column) * unit, y: CGFloat(cell.row) * unit, width: unit, height: unit)
      light.cornerRadius = unit / 2
      light.opacity = 0
      light.backgroundColor = UIColor.white.cgColor
      wave.addSublayer(light)
      let pulse = CAKeyframeAnimation(keyPath: "opacity")
      pulse.values = [0, human ? 0.52 : 0.24, 0]
      pulse.duration = Motion.dissolve.seconds
      let size = CABasicAnimation(keyPath: "transform.scale")
      size.fromValue = 0.36
      size.toValue = 1.32
      size.duration = pulse.duration
      let group = CAAnimationGroup()
      group.animations = reduced ? [pulse] : [pulse, size]
      group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      group.duration = pulse.duration
      group.beginTime = now + (index == 0 ? 0 : Double(Rhythm.ripple(index - 1)) / 1000)
      light.add(group, forKey: "ripple")
    }
    CATransaction.commit()
  }
}
