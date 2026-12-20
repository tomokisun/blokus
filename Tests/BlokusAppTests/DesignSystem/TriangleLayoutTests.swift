import DesignSystem
import Domain
import Foundation
import Testing

extension AppBaseSuite {
  @Test
  func triangleLayoutHitTestingFindsEveryTrigonCell() {
    let geometry = BoardGeometry.trigon
    let layout = TriangleLayout(fittingWidth: 360, columns: geometry.width)
    #expect(abs(layout.size(columns: geometry.width, rows: geometry.height).width - 360) < 0.001)

    for index in 0..<geometry.cellCount where geometry.isPlayable(index: index) {
      let cell = geometry.point(at: index)
      #expect(layout.cell(at: layout.centroid(of: cell)) == cell)

      // Points just inside each corner still belong to the cell.
      let centroid = layout.centroid(of: cell)
      for vertex in layout.vertices(of: cell) {
        let inside = CGPoint(x: vertex.x + (centroid.x - vertex.x) * 0.1, y: vertex.y + (centroid.y - vertex.y) * 0.1)
        #expect(layout.cell(at: inside) == cell)
      }
    }
  }

  @Test
  func triangleLayoutVerticesMatchOrientation() {
    let layout = TriangleLayout(side: 10)
    let up = layout.vertices(of: BoardPoint(x: 0, y: 0))
    #expect(up[0] == CGPoint(x: 5, y: 0))
    #expect(up[1].y == layout.rowHeight && up[2].y == layout.rowHeight)
    let down = layout.vertices(of: BoardPoint(x: 1, y: 0))
    #expect(down[0] == CGPoint(x: 5, y: 0))
    #expect(down[1] == CGPoint(x: 15, y: 0))
    #expect(down[2].y == layout.rowHeight)
  }
}
