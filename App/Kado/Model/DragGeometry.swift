import CoreGraphics
import KadoRules

struct DragGeometry {
  let viewport: BoardViewport
  let side: CGFloat
  var unit: CGFloat { viewport.unit(side) }
  var clearance: CGFloat { max(28, unit + 8) }

  func proposal(at point: CGPoint, facing: Orientation) -> Move? {
    guard (0...side).contains(point.x),
      (0...(side + clearance + 10)).contains(point.y)
    else { return nil }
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
    return CGPoint(
      x: min(side - halfWidth, max(halfWidth, point.x)),
      y: max(halfHeight, point.y - clearance - halfHeight))
  }

  func badge(for move: Move, avoiding finger: CGPoint) -> CGPoint {
    let frame = viewport.frame(of: move, side: side)
    let radius: CGFloat = 16
    func clipped(_ coordinate: CGFloat) -> CGFloat {
      min(side - radius, max(radius, coordinate))
    }
    let targets = [
      CGPoint(x: frame.midX, y: frame.minY - 19),
      CGPoint(x: frame.maxX + 19, y: frame.midY),
      CGPoint(x: frame.minX - 19, y: frame.midY),
      CGPoint(x: frame.midX, y: frame.maxY + 19),
    ]
    for target in targets
    where (radius...side - radius).contains(target.x)
      && (radius...side - radius).contains(target.y)
      && hypot(target.x - finger.x, target.y - finger.y) >= 46
    {
      return target
    }
    let direction: CGFloat = finger.y >= side / 2 ? -1 : 1
    return CGPoint(x: clipped(frame.midX), y: clipped(finger.y + direction * 52))
  }
}
