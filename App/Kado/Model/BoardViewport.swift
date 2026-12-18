import CoreGraphics
import KadoRules

struct BoardViewport: Equatable, Sendable {
  private(set) var scale: CGFloat = 1
  private(set) var offset: CGPoint = .zero

  func unit(_ side: CGFloat) -> CGFloat { side * scale / CGFloat(Cell.boardSize) }

  func cell(at point: CGPoint, side: CGFloat) -> Cell {
    let step = max(0.01, unit(side))
    return Cell(
      row: Int(floor((point.y - offset.y) / step)),
      column: Int(floor((point.x - offset.x) / step)))
  }

  func zoomed(to factor: CGFloat, around anchor: CGPoint, now focus: CGPoint, side: CGFloat) -> Self
  {
    let value = min(2.5, max(1, factor))
    let origin = CGPoint(
      x: focus.x - (anchor.x - offset.x) * value / scale,
      y: focus.y - (anchor.y - offset.y) * value / scale)
    return Self(scale: value, offset: .zero).panned(by: origin, side: side)
  }

  func panned(by delta: CGPoint, side: CGFloat) -> Self {
    let limit = side * (1 - scale)
    let result = CGPoint(
      x: min(0, max(limit, offset.x + delta.x)),
      y: min(0, max(limit, offset.y + delta.y)))
    return Self(scale: scale, offset: result)
  }

  func following(_ point: CGPoint, side: CGFloat, elapsed: Double = 1.0 / 60) -> Self {
    guard scale > 1 else { return self }
    let travel = 240 * min(1.0 / 30, max(0, elapsed))
    func speed(_ distance: CGFloat) -> CGFloat {
      if distance < 36 { return travel * (36 - distance) / 36 }
      if side - distance < 36 { return -travel * (36 - side + distance) / 36 }
      return 0
    }
    return panned(by: CGPoint(x: speed(point.x), y: speed(point.y)), side: side)
  }

  func frame(of move: Move, side: CGFloat) -> CGRect {
    let size = unit(side)
    return CGRect(
      x: offset.x + CGFloat(move.origin.column) * size,
      y: offset.y + CGFloat(move.origin.row) * size,
      width: CGFloat(move.orientation.width) * size,
      height: CGFloat(move.orientation.height) * size)
  }

  func shows(_ move: Move, side: CGFloat) -> Bool {
    CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: -0.01, dy: -0.01)
      .contains(frame(of: move, side: side))
  }

  func revealing(_ move: Move, side: CGFloat) -> Self {
    let step = unit(side)
    func shift(_ origin: Int, _ length: Int, _ translation: CGFloat) -> CGFloat {
      let start = CGFloat(origin) * step + translation
      let end = start + CGFloat(length) * step
      if start < 0 { return -start }
      return min(0, side - end)
    }
    return panned(
      by: CGPoint(
        x: shift(move.origin.column, move.orientation.width, offset.x),
        y: shift(move.origin.row, move.orientation.height, offset.y)), side: side)
  }
}
