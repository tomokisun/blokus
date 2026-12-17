import KadoRules
import SwiftUI
import UIKit

struct BoardTouches: UIViewRepresentable {
  let draft: PlacementModel
  let position: Position
  let enabled: Bool
  let reduceMotion: Bool

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.backgroundColor = .clear
    let driver = context.coordinator
    let tap = UITapGestureRecognizer(target: driver, action: #selector(Coordinator.tap))
    let doubleTap = UITapGestureRecognizer(target: driver, action: #selector(Coordinator.doubleTap))
    doubleTap.numberOfTapsRequired = 2
    tap.require(toFail: doubleTap)
    let pan = UIPanGestureRecognizer(target: driver, action: #selector(Coordinator.pan))
    pan.maximumNumberOfTouches = 1
    let pinch = UIPinchGestureRecognizer(target: driver, action: #selector(Coordinator.pinch))
    for recognizer in [tap, doubleTap, pan, pinch] { view.addGestureRecognizer(recognizer) }
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    context.coordinator.board = self
    uiView.isUserInteractionEnabled = enabled && !draft.isDragging
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  @MainActor final class Coordinator: NSObject {
    var board: BoardTouches
    private var initial = BoardViewport()
    private var anchor = CGPoint.zero
    private var dragged: Move?

    init(_ board: BoardTouches) { self.board = board }

    @objc func tap(_ sender: UITapGestureRecognizer) {
      guard let view = sender.view else { return }
      let cell = board.draft.viewport.cell(at: sender.location(in: view), side: view.bounds.width)
      board.draft.target(cell, in: board.position)
    }

    @objc func doubleTap(_ sender: UITapGestureRecognizer) {
      guard let view = sender.view else { return }
      let viewport = board.draft.viewport
      let focus = sender.location(in: view)
      let scale: CGFloat = viewport.scale > 1 ? 1 : 2.5
      withAnimation(board.reduceMotion ? nil : .slide) {
        board.draft.viewport = viewport.zoomed(
          to: scale, around: focus, now: focus, side: view.bounds.width)
      }
    }

    @objc func pinch(_ sender: UIPinchGestureRecognizer) {
      guard let view = sender.view, !board.draft.isDragging else { return }
      if sender.state == .began {
        initial = board.draft.viewport
        anchor = sender.location(in: view)
      }
      guard sender.state == .began || sender.state == .changed else { return }
      board.draft.viewport = initial.zoomed(
        to: initial.scale * sender.scale, around: anchor, now: sender.location(in: view),
        side: view.bounds.width)
    }

    @objc func pan(_ sender: UIPanGestureRecognizer) {
      guard let view = sender.view, !board.draft.isDragging else { return }
      let delta = sender.translation(in: view)
      let side = view.bounds.width
      if sender.state == .began {
        initial = board.draft.viewport
        let location = sender.location(in: view)
        anchor = CGPoint(x: location.x - delta.x, y: location.y - delta.y)
        let cell = initial.cell(at: anchor, side: side)
        if let preview = board.draft.preview, preview.cells.contains(cell) {
          dragged = preview
        } else {
          dragged = nil
        }
      }
      guard [.began, .changed, .ended].contains(sender.state) else {
        dragged = nil
        return
      }
      if let move = dragged {
        let step = initial.unit(side)
        let row = move.origin.row + Int((delta.y / step).rounded())
        let column = move.origin.column + Int((delta.x / step).rounded())
        let origin = Cell(
          row: min(Cell.boardSize - move.orientation.height, max(row, 0)),
          column: min(Cell.boardSize - move.orientation.width, max(column, 0)))
        board.draft.show(Move(orientation: move.orientation, origin: origin), in: board.position)
      } else {
        board.draft.viewport = initial.panned(by: delta, side: side)
      }
    }
  }
}
