import CoreGraphics
import KadoRules
import Observation

struct Lift: Equatable {
  let facing: Orientation
  let source: CGPoint
  var returning = false

  func center(finger: CGPoint, unit: CGFloat) -> CGPoint {
    if returning { return source }
    return CGPoint(x: finger.x, y: finger.y - 22 - CGFloat(facing.height) * unit / 2)
  }
}

enum Step: CaseIterable {
  case up, left, right, down
  var delta: Cell {
    switch self {
    case .up: Cell(row: -1, column: 0)
    case .left: Cell(row: 0, column: -1)
    case .right: Cell(row: 0, column: 1)
    case .down: Cell(row: 1, column: 0)
    }
  }
}

@MainActor @Observable
final class TouchTrace {
  var point = CGPoint.zero
}

@MainActor @Observable
final class PlacementModel {
  let trace = TouchTrace()
  @ObservationIgnored private var lastDragProposal: Move?
  @ObservationIgnored private var lastContact: ContinuousClock.Instant?
  @ObservationIgnored private var lastMagnet: ContinuousClock.Instant?
  @ObservationIgnored private var ghostPoint = CGPoint.zero
  private struct GhostDrag {
    let grabOffset: CGPoint
  }

  private var ghostDrag: GhostDrag?
  private(set) var selected: Orientation?
  private(set) var preview: Move?
  private(set) var lift: Lift?
  @ObservationIgnored private var itinerary: [Move] = []
  private(set) var candidate: Candidate?

  struct Candidate {
    let number: Int
    let count: Int
    let turned: Bool
  }
  private(set) var snaps = 0
  private(set) var rejections = 0
  var viewport = BoardViewport()
  var adjusting = false

  var isDragging: Bool { lift?.returning == false }

  var movingPreview: Bool { ghostDrag != nil }
  var followingTouch: Bool { movingPreview || isDragging }

  private func endTour() {
    itinerary = []
    candidate = nil
  }

  func cancel() {
    adjusting = false
    endTour()
    ghostDrag = nil
    selected = nil
    preview = nil
    lift = nil
    lastContact = nil
    lastMagnet = nil
    lastDragProposal = nil
  }

  func select(_ piece: Piece, in position: Position) {
    guard position.turn == .blue, position[.blue].inventory.contains(piece) else { return }
    if selected?.piece == piece {
      rotate(in: position)
    } else {
      cancel()
      selected = piece.initialOrientation
    }
  }

  func rotate(in position: Position) {
    guard let selected else { return }
    orient(selected.rotatedClockwise(), in: position)
  }

  func flip(in position: Position) {
    guard let selected else { return }
    orient(selected.flippedHorizontally(), in: position)
  }

  private func orient(_ orientation: Orientation, in position: Position) {
    endTour()
    selected = orientation
    guard let preview else { return }
    let center = Cell(
      row: preview.origin.row + preview.orientation.height / 2,
      column: preview.origin.column + preview.orientation.width / 2)
    target(center, in: position)
  }

  func target(_ cell: Cell, in position: Position) {
    guard let selected, cell.isOnBoard else { return }
    let origin = Cell(
      row: min(Cell.boardSize - selected.height, max(0, cell.row - selected.height / 2)),
      column: min(Cell.boardSize - selected.width, max(0, cell.column - selected.width / 2)))
    show(Move(orientation: selected, origin: origin), in: position)
  }

  func show(_ proposal: Move, in position: Position) {
    if followingTouch && lastDragProposal == proposal { return }
    endTour()
    lastDragProposal = followingTouch ? proposal : nil
    let legal = position.assistedMove(near: proposal)
    let result = legal ?? proposal
    guard preview != result else { return }
    if legal != nil {
      if !followingTouch {
        snaps += 1
      } else if preview.map(position.isLegal) != true {
        registerSnap(last: &lastContact)
      } else if result != proposal {
        registerSnap(last: &lastMagnet)
      }
    }
    selected = result.orientation
    preview = result
  }

  private func registerSnap(last: inout ContinuousClock.Instant?) {
    let now = ContinuousClock.now
    guard last.map({ now - $0 >= .milliseconds(85) }) ?? true else { return }
    last = now
    snaps += 1
  }

  func step(_ direction: Step) {
    guard let preview else { return }
    let next = Cell(
      row: preview.origin.row + direction.delta.row,
      column: preview.origin.column + direction.delta.column)
    let move = Move(orientation: preview.orientation, origin: next)
    if move.isOnBoard {
      endTour()
      self.preview = move
      snaps += 1
    }
  }

  func cycle(_ options: PlayOptions, side: CGFloat, forward: Bool = true) {
    guard let selected else { return }
    if itinerary.isEmpty {
      var buckets = Array(repeating: [Move](), count: 4)
      for move in options[selected.piece] {
        let facing = move.orientation == selected ? 0 : 2
        let visible = viewport.shows(move, side: side) ? 0 : 1
        buckets[facing + visible].append(move)
      }
      itinerary = buckets.flatMap { $0 }
    }
    let count = itinerary.count
    guard count > 0 else { return }
    let index = preview.flatMap { itinerary.firstIndex(of: $0) } ?? (forward ? -1 : 0)
    let next = (index + (forward ? 1 : -1) + count) % count
    let move = itinerary[next]
    candidate = Candidate(number: next + 1, count: count, turned: selected != move.orientation)
    self.selected = move.orientation
    if preview != move { snaps += 1 }
    preview = move
    reveal(side: side)
  }

  func beginPreviewDrag(at point: CGPoint, side: CGFloat) {
    ghostDrag = nil
    guard !isDragging, let preview,
      preview.cells.contains(viewport.cell(at: point, side: side))
    else { return }
    let unit = viewport.unit(side)
    let grabOffset = CGPoint(
      x: point.x - viewport.offset.x - CGFloat(preview.origin.column) * unit,
      y: point.y - viewport.offset.y - CGFloat(preview.origin.row) * unit)
    ghostPoint = point
    ghostDrag = GhostDrag(grabOffset: grabOffset)
  }

  func dragPreview(to point: CGPoint, side: CGFloat, position: Position) {
    guard let ghostDrag, let selected else { return }
    ghostPoint = point
    let unit = viewport.unit(side)
    let row = Int(((point.y - viewport.offset.y - ghostDrag.grabOffset.y) / unit).rounded())
    let column = Int(((point.x - viewport.offset.x - ghostDrag.grabOffset.x) / unit).rounded())
    let origin = Cell(
      row: min(Cell.boardSize - selected.height, max(0, row)),
      column: min(Cell.boardSize - selected.width, max(0, column)))
    show(Move(orientation: selected, origin: origin), in: position)
  }

  func endPreviewDrag() {
    ghostDrag = nil
    lastDragProposal = nil
  }

  func followEdge(board: CGRect, position: Position) {
    if movingPreview {
      let point = ghostPoint
      let edge = CGPoint(
        x: min(board.width, max(0, point.x)), y: min(board.height, max(0, point.y)))
      let next = viewport.following(edge, side: board.width)
      if next != viewport {
        viewport = next
        dragPreview(to: point, side: board.width, position: position)
      }
    } else {
      followFinger(board: board, position: position, pan: true)
    }
  }

  func drag(
    facing: Orientation, source: CGPoint, finger: CGPoint, board: CGRect, position: Position
  ) {
    guard position.turn == .blue, !movingPreview else { return }
    if !isDragging {
      lift = Lift(facing: facing, source: source)
      selected = facing
    }
    trace.point = finger
    followFinger(board: board, position: position)
  }

  func followFinger(board: CGRect, position: Position, pan: Bool = false) {
    guard let lift, !lift.returning else { return }
    guard board.contains(trace.point) else {
      lastDragProposal = nil
      preview = nil
      return
    }
    let point = CGPoint(x: trace.point.x - board.minX, y: trace.point.y - board.minY)
    if pan { viewport = viewport.following(point, side: board.width) }
    target(viewport.cell(at: point, side: board.width), in: position)
  }

  func reject() {
    rejections += 1
    if isDragging {
      lift?.returning = true
      preview = nil
    }
  }

  func returned() {
    if lift?.returning == true { cancel() }
  }

  func needsReveal(side: CGFloat) -> Bool {
    guard let preview else { return false }
    return !viewport.shows(preview, side: side)
  }

  func reveal(side: CGFloat) {
    if let preview { viewport = viewport.revealing(preview, side: side) }
  }

  func commit(to model: GameModel, side: CGFloat) {
    if needsReveal(side: side) {
      if isDragging { reject() } else { reveal(side: side) }
      return
    }
    guard let preview, model.place(preview) else {
      reject()
      return
    }
    cancel()
  }
}
