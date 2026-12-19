import KadoRules
import SwiftUI
import UIKit

struct BoardTouches: UIViewRepresentable {
  let draft: PlacementModel
  let position: Position
  let enabled: Bool
  let reduceMotion: Bool
  let hurry: (() -> Void)?

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.backgroundColor = .clear
    let driver = context.coordinator
    let tap = UITapGestureRecognizer(target: driver, action: #selector(Coordinator.tap))
    let doubleTap = UITapGestureRecognizer(target: driver, action: #selector(Coordinator.doubleTap))
    doubleTap.numberOfTapsRequired = 2
    driver.placement = tap
    driver.zoom = doubleTap
    let pan = UIPanGestureRecognizer(target: driver, action: #selector(Coordinator.pan))
    pan.maximumNumberOfTouches = 1
    let pinch = UIPinchGestureRecognizer(target: driver, action: #selector(Coordinator.pinch))
    for recognizer in [tap, doubleTap, pan, pinch] { view.addGestureRecognizer(recognizer) }
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    let driver = context.coordinator
    driver.board = self
    driver.placement?.isEnabled = draft.selected != nil || hurry != nil
    driver.zoom?.isEnabled = draft.selected == nil
    uiView.isUserInteractionEnabled = enabled && !draft.isDragging
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  @MainActor final class Coordinator: NSObject {
    var board: BoardTouches
    weak var placement: UITapGestureRecognizer?
    weak var zoom: UITapGestureRecognizer?
    private var initial = BoardViewport()
    private var anchor = CGPoint.zero
    private var atZoomLimit = false

    init(_ board: BoardTouches) { self.board = board }

    @objc func tap(_ sender: UITapGestureRecognizer) {
      guard let view = sender.view else { return }
      if board.draft.selected == nil {
        board.hurry?()
        return
      }
      let cell = board.draft.viewport.cell(at: sender.location(in: view), side: view.bounds.width)
      board.draft.target(cell, in: board.position)
    }

    @objc func doubleTap(_ sender: UITapGestureRecognizer) {
      guard let view = sender.view else { return }
      let viewport = board.draft.viewport
      let focus = sender.location(in: view)
      let scale: CGFloat = viewport.scale > 1 ? 1 : 2.5
      board.draft.haptics?.play(.zoomLimit)
      withAnimation(board.reduceMotion ? nil : Motion.travel.animation) {
        board.draft.viewport = viewport.zoomed(
          to: scale, around: focus, now: focus, side: view.bounds.width)
      }
    }

    @objc func pinch(_ sender: UIPinchGestureRecognizer) {
      guard let view = sender.view, !board.draft.followingTouch else { return }
      if sender.state == .began {
        initial = board.draft.viewport
        anchor = sender.location(in: view)
        atZoomLimit = false
      }
      guard sender.state == .began || sender.state == .changed else { return }
      let target = initial.scale * sender.scale
      let clipped = target < 1 || target > 2.5
      if clipped && !atZoomLimit { board.draft.haptics?.play(.zoomLimit) }
      atZoomLimit = clipped
      board.draft.viewport = initial.zoomed(
        to: target, around: anchor, now: sender.location(in: view),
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
        board.draft.beginPreviewDrag(at: anchor, side: side)
      }
      guard [.began, .changed, .ended].contains(sender.state) else {
        board.draft.endPreviewDrag()
        return
      }
      if board.draft.movingPreview {
        board.draft.dragPreview(to: sender.location(in: view), side: side, position: board.position)
        if sender.state == .ended { board.draft.endPreviewDrag(in: board.position) }
      } else {
        board.draft.viewport = initial.panned(by: delta, side: side)
      }
    }
  }
}
