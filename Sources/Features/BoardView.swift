#if canImport(SwiftUI) && (os(iOS) || os(tvOS) || os(macOS) || os(watchOS) || os(visionOS))
import ComposableArchitecture
import DesignSystem
import Domain
import SwiftUI

public struct BoardView: View {
  @Environment(\.cellSize) var cellSize
  let store: StoreOf<Game>

  public init(store: StoreOf<Game>) {
    self.store = store
  }

  public var body: some View {
    let state = store.gameState
    let highlightCells = store.highlightCells

    switch state.edition {
    case .classic:
      squareBoard(state: state, highlightCells: highlightCells)
    case .trigon:
      TrigonBoardView(
        state: state,
        highlightCells: highlightCells,
        width: cellSize * CGFloat(BoardConstants.boardSize)
      ) { point in
        store.send(.boardCellTapped(point))
      }
    }
  }

  private func squareBoard(state: GameState, highlightCells: Set<BoardPoint>) -> some View {
    let previewCells = previewCellsAt()

    return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
      ForEach(0..<BoardConstants.boardSize, id: \.self) { y in
        GridRow {
          ForEach(0..<BoardConstants.boardSize, id: \.self) { x in
            let point = BoardPoint(x: x, y: y)
            let owner = state.board[point]
            let isPreview = previewCells.contains(point)
            let isHighlight = highlightCells.contains(point)

            Group {
              if let owner {
                Rectangle()
                  .fill(PlayerColor.color(for: owner, in: state))
              } else if isPreview {
                Rectangle()
                  .fill(Color.green.opacity(0.5))
              } else if isHighlight {
                Rectangle()
                  .fill(Color.purple.opacity(0.4))
              } else {
                Rectangle()
                  .fill(Color.gray.opacity(0.2))
              }
            }
            .frame(width: cellSize, height: cellSize)
            .border(Color.black, width: 0.5)
            .contentShape(Rectangle())
            .onTapGesture {
              store.send(.boardCellTapped(point))
            }
          }
        }
      }
    }
  }

  private func previewCellsAt() -> Set<BoardPoint> {
    []
  }
}

/// Hexagonal Trigon board drawn as triangles, with uncovered starting points marked by a dot.
private struct TrigonBoardView: View {
  let state: GameState
  let highlightCells: Set<BoardPoint>
  let width: CGFloat
  let onTap: (BoardPoint) -> Void

  var body: some View {
    let geometry = state.geometry
    let layout = TriangleLayout(fittingWidth: width, columns: geometry.width)
    let size = layout.size(columns: geometry.width, rows: geometry.height)

    Canvas { context, _ in
      for index in 0..<geometry.cellCount where geometry.isPlayable(index: index) {
        let point = geometry.point(at: index)
        let path = layout.path(of: point)
        let fill: Color
        if let owner = state.board[index] {
          fill = PlayerColor.color(for: owner, in: state)
        } else if highlightCells.contains(point) {
          fill = Color.purple.opacity(0.4)
        } else {
          fill = Color.gray.opacity(0.2)
        }
        context.fill(path, with: .color(fill))
        context.stroke(path, with: .color(.black), lineWidth: 0.5)
      }

      let radius = layout.side * 0.12
      for start in geometry.sharedStartingPoints where state.board[start] == nil {
        let center = layout.centroid(of: start)
        let dot = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: dot), with: .color(.black.opacity(0.6)))
      }
    }
    .frame(width: size.width, height: size.height)
    .contentShape(Rectangle())
    .onTapGesture { location in
      let point = layout.cell(at: location)
      if geometry.contains(point) {
        onTap(point)
      }
    }
  }
}
#endif
