import CoreGraphics

struct TilePoint: Hashable, Sendable {
  let x: Int
  let y: Int

  init(_ x: Int, _ y: Int) {
    self.x = x
    self.y = y
  }

  func shifted(_ dx: Int, _ dy: Int) -> Self { Self(x + dx, y + dy) }

  static let emblem: [[TilePoint]] = {
    let first = [Self(1, 0), Self(2, 0), Self(1, 1)]
    return Array(
      sequence(first: first) { piece in
        piece.map { Self(4 - $0.y, $0.x) }
      }.prefix(4))
  }()
}

struct TileContour {
  let corners: [TilePoint]

  init(_ cells: [TilePoint]) {
    let occupied = Set(cells)
    var boundary: [TilePoint: TilePoint] = [:]
    for p in cells {
      let topRight = p.shifted(1, 0)
      let bottomRight = p.shifted(1, 1)
      let bottomLeft = p.shifted(0, 1)
      if !occupied.contains(p.shifted(0, -1)) { boundary[p] = topRight }
      if !occupied.contains(p.shifted(1, 0)) { boundary[topRight] = bottomRight }
      if !occupied.contains(p.shifted(0, 1)) { boundary[bottomRight] = bottomLeft }
      if !occupied.contains(p.shifted(-1, 0)) { boundary[bottomLeft] = p }
    }
    guard var point = cells.min(by: { ($0.y, $0.x) < ($1.y, $1.x) }) else {
      corners = []
      return
    }
    var turns: [TilePoint] = []
    while let next = boundary.removeValue(forKey: point) {
      if let after = boundary[next], point.x == after.x || point.y == after.y {
        point = next
        continue
      }
      turns.append(next)
      point = next
    }
    corners = turns
  }

  func path(unit: CGFloat, gap: CGFloat, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    for index in corners.indices {
      let p = corners[index]
      let previous = corners[(index + corners.count - 1) % corners.count]
      let next = corners[(index + 1) % corners.count]
      let dx = CGFloat((p.x - previous.x).signum())
      let dy = CGFloat((p.y - previous.y).signum())
      let ex = CGFloat((next.x - p.x).signum())
      let ey = CGFloat((next.y - p.y).signum())
      let x = CGFloat(p.x) * unit - gap * (dy + ey)
      let y = CGFloat(p.y) * unit + gap * (dx + ex)
      let r = max(0, min(unit / 2 - gap, radius)) * (dx * ey > dy * ex ? 1 : 0.60)
      let start = CGPoint(x: x - dx * r, y: y - dy * r)
      if index == 0 { path.move(to: start) } else { path.addLine(to: start) }
      path.addQuadCurve(
        to: CGPoint(x: x + ex * r, y: y + ey * r),
        control: CGPoint(x: x, y: y))
    }
    path.closeSubpath()
    return path
  }
}
