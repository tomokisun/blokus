#if canImport(SwiftUI) && (os(iOS) || os(tvOS) || os(macOS) || os(watchOS) || os(visionOS))
import SwiftUI
import Domain

public struct PieceView: View {
  public let cellSize: CGFloat
  public let cells: [BoardPoint]
  public let color: Color
  public let edition: GameEdition

  public init(cellSize: CGFloat, cells: [BoardPoint], color: Color, edition: GameEdition = .classic) {
    self.cellSize = cellSize
    self.cells = cells
    self.color = color
    self.edition = edition
  }

  public var body: some View {
    Group {
      switch edition {
      case .classic:
        squares
      case .trigon:
        triangles
      }
    }
    .frame(minWidth: cellSize * 5, minHeight: cellSize * 5)
  }

  private var squares: some View {
    let minX = cells.map(\.x).min() ?? 0
    let minY = cells.map(\.y).min() ?? 0
    let maxX = cells.map(\.x).max() ?? 0
    let maxY = cells.map(\.y).max() ?? 0
    let normalizedCells = Set(cells.map { BoardPoint(x: $0.x - minX, y: $0.y - minY) })

    return Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
      ForEach(0...(max(maxY - minY, 0)), id: \.self) { row in
        GridRow {
          ForEach(0...(max(maxX - minX, 0)), id: \.self) { col in
            if normalizedCells.contains(BoardPoint(x: col, y: row)) {
              Rectangle()
                .fill(color)
                .frame(width: cellSize, height: cellSize)
                .border(Color.white, width: 1)
            } else {
              Rectangle()
                .fill(Color.clear)
                .frame(width: cellSize, height: cellSize)
            }
          }
        }
      }
    }
  }

  /// Triangle cells are drawn where they are: piece orientations already start at the top-left, and shifting them by
  /// an odd amount would turn the triangles upside down.
  private var triangles: some View {
    let layout = TriangleLayout(side: cellSize * 1.2)
    let minX = cells.map(\.x).min() ?? 0
    let maxX = cells.map(\.x).max() ?? 0
    let maxY = cells.map(\.y).max() ?? 0
    let size = layout.size(columns: maxX + 1, rows: maxY + 1)
    let leadingInset = CGFloat(minX) * layout.side / 2

    return Canvas { context, _ in
      context.translateBy(x: -leadingInset, y: 0)
      for cell in cells {
        let path = layout.path(of: cell)
        context.fill(path, with: .color(color))
        context.stroke(path, with: .color(.white), lineWidth: 1)
      }
    }
    .frame(width: size.width - leadingInset, height: size.height)
  }
}
#endif
