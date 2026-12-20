import Domain
import Foundation

/// Screen positions of Trigon triangles.
///
/// Triangle `(x, y)` points up when `x + y` is even. Its centre column sits at `(x + 1) * side / 2` and it spans one
/// row of height `side * √3 / 2`, so neighbouring triangles in a row overlap by half a side.
public struct TriangleLayout: Sendable {
  public let side: CGFloat

  public init(side: CGFloat) {
    self.side = side
  }

  /// Layout whose `columns` triangle slots fill `width`.
  public init(fittingWidth width: CGFloat, columns: Int) {
    self.side = width * 2 / CGFloat(max(1, columns + 1))
  }

  public var rowHeight: CGFloat {
    side * sqrt(3) / 2
  }

  /// Size taken by a grid of `columns` x `rows` triangle slots.
  public func size(columns: Int, rows: Int) -> CGSize {
    CGSize(width: CGFloat(columns + 1) * side / 2, height: CGFloat(rows) * rowHeight)
  }

  public func vertices(of cell: BoardPoint) -> [CGPoint] {
    let left = CGFloat(cell.x) * side / 2
    let middle = left + side / 2
    let right = left + side
    let top = CGFloat(cell.y) * rowHeight
    let bottom = top + rowHeight
    if BoardGeometry.isUpTriangle(cell) {
      return [CGPoint(x: middle, y: top), CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom)]
    }
    return [CGPoint(x: left, y: top), CGPoint(x: right, y: top), CGPoint(x: middle, y: bottom)]
  }

  public func centroid(of cell: BoardPoint) -> CGPoint {
    let fraction: CGFloat = BoardGeometry.isUpTriangle(cell) ? 2.0 / 3.0 : 1.0 / 3.0
    return CGPoint(x: CGFloat(cell.x + 1) * side / 2, y: (CGFloat(cell.y) + fraction) * rowHeight)
  }

  /// The triangle slot containing `location` (which may lie outside the board).
  public func cell(at location: CGPoint) -> BoardPoint {
    let rowPosition = location.y / rowHeight
    let y = Int(rowPosition.rounded(.down))
    let depth = rowPosition - CGFloat(y)
    // Position in half sides, so that triangle x is centred on x.
    let column = 2 * location.x / side - 1
    let x = Int(column.rounded(.down))
    let offset = column - CGFloat(x)
    // An up triangle is `2 * depth` half sides wide at that depth, a down triangle `2 * (1 - depth)`.
    let reach = BoardGeometry.isUpTriangle(BoardPoint(x: x, y: y)) ? depth : 1 - depth
    return BoardPoint(x: offset < reach ? x : x + 1, y: y)
  }
}

#if canImport(SwiftUI) && (os(iOS) || os(tvOS) || os(macOS) || os(watchOS) || os(visionOS))
import SwiftUI

extension TriangleLayout {
  public func path(of cell: BoardPoint) -> Path {
    var path = Path()
    path.addLines(vertices(of: cell))
    path.closeSubpath()
    return path
  }
}
#endif
