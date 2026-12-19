import CoreGraphics
import KadoRules

struct DragGeometry {
  let viewport: BoardViewport
  let side: CGFloat
  var preference = LiftPreference()
  var unit: CGFloat { viewport.unit(side) }
  var clearance: CGFloat { max(28, unit + 8) + preference.extraClearance }

  func canMeasureLift(of move: Move, at touch: CGPoint) -> Bool {
    guard viewport.scale == 1, proposal(at: touch, facing: move.orientation) == move else {
      return false
    }
    let frame = viewport.frame(of: move, side: side)
    return frame.minY > 0 && abs(touch.y - frame.maxY - clearance) <= unit / 2 + 0.01
  }

  func proposal(at point: CGPoint, facing: Orientation) -> Move? {
    guard (0...side).contains(point.x), (0...side).contains(point.y) else { return nil }
    func origin(_ raw: CGFloat, offset: CGFloat, length: Int) -> Int {
      let first = max(0, Int(ceil(-offset / unit - 0.001)))
      let last = min(Cell.boardSize, Int(floor((side - offset) / unit + 0.001))) - length
      return min(last, max(first, Int(((raw - offset) / unit).rounded())))
    }
    let center = liftedCenter(at: point, facing: facing)
    let x = center.x - CGFloat(facing.width) * unit / 2
    let y = center.y - CGFloat(facing.height) * unit / 2
    return Move(
      orientation: facing,
      origin: Cell(
        row: origin(y, offset: viewport.offset.y, length: facing.height),
        column: origin(x, offset: viewport.offset.x, length: facing.width)))
  }

  func liftedCenter(at point: CGPoint, facing: Orientation) -> CGPoint {
    let halfWidth = CGFloat(facing.width) * unit / 2
    let halfHeight = CGFloat(facing.height) * unit / 2
    let lift = clearance + halfHeight
    let distance = side - point.y
    let ramp = distance >= 0 ? max(0, distance - unit) : -distance
    let span = min(side - unit, max(unit * 5, lift * 2))
    let t = min(1, ramp / max(1, span))
    let offset = lift * t * t * (3 - 2 * t)
    return CGPoint(
      x: min(side - halfWidth, max(halfWidth, point.x)),
      y: max(halfHeight, point.y - offset))
  }

  struct Loupe {
    let unit: CGFloat
    let frame: CGRect
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
  }

  func loupe(for move: Move, avoiding finger: CGPoint) -> Loupe? {
    let piece = viewport.frame(of: move, side: side)
    let floating = liftedCenter(at: finger, facing: move.orientation)
    let lowerEdge = floating.y + piece.height / 2
    let topRow = ceil(-viewport.offset.y / unit - 0.001) * unit + viewport.offset.y
    let obstructed = finger.y <= max(lowerEdge, topRow + piece.height) + 22
    let snappedBelow = piece.maxY > lowerEdge + unit / 2 + 0.01
    guard obstructed || (snappedBelow && piece.insetBy(dx: -22, dy: -22).contains(finger)) else {
      return nil
    }
    let width = CGFloat(move.orientation.width)
    let height = CGFloat(move.orientation.height)
    let scale = min(30, 62 / max(width, height))
    let size = CGSize(width: width * scale + 50, height: max(48, height * scale + 20))
    let bounds = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 6, dy: 6)
    let x = min(bounds.maxX - size.width, max(bounds.minX, finger.x - size.width / 2))
    let y = min(bounds.maxY - size.height, max(bounds.minY, finger.y - size.height / 2))
    let targets = [
      CGPoint(x: max(piece.maxX + 10, finger.x + 40), y: y),
      CGPoint(x: min(piece.minX - 10, finger.x - 40) - size.width, y: y),
      CGPoint(x: x, y: min(piece.minY - 10, finger.y - 40) - size.height),
      CGPoint(x: x, y: max(piece.maxY + 10, finger.y + 40)),
    ]
    for origin in targets {
      let frame = CGRect(origin: origin, size: size)
      if bounds.contains(frame) { return Loupe(unit: scale, frame: frame) }
    }
    return nil
  }

  func badge(for move: Move, avoiding finger: CGPoint) -> CGPoint {
    let frame = viewport.frame(of: move, side: side)
    let radius: CGFloat = 16
    func clipped(_ coordinate: CGFloat) -> CGFloat {
      min(side - radius, max(radius, coordinate))
    }
    for gap in stride(from: CGFloat(19), through: 55, by: 4) {
      let targets = [
        CGPoint(x: clipped(frame.midX), y: frame.minY - gap),
        CGPoint(x: frame.maxX + gap, y: clipped(frame.midY)),
        CGPoint(x: frame.minX - gap, y: clipped(frame.midY)),
        CGPoint(x: clipped(frame.midX), y: frame.maxY + gap),
      ]
      for target in targets
      where (radius...side - radius).contains(target.x)
        && (radius...side - radius).contains(target.y)
        && hypot(target.x - finger.x, target.y - finger.y) >= 46
      {
        return target
      }
    }
    let direction: CGFloat = finger.y >= side / 2 ? -1 : 1
    return CGPoint(x: clipped(frame.midX), y: clipped(finger.y + direction * 52))
  }
}
