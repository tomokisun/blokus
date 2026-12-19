import CoreGraphics
import Foundation
import KadoRules
import Observation

struct Lift: Equatable {
  let facing: Orientation
  let source: CGPoint
  let beganWhilePlanning: Bool
  let thumb: ThumbSide?
  let preference: LiftPreference
  var returning = false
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
  let human: Player
  let trace = TouchTrace()

  let haptics: Haptics?

  @ObservationIgnored var habits: PlayerHabits
  @ObservationIgnored var saveHabits: (() -> Void)?
  private(set) var controlSide: ThumbSide

  init(human: Player = .blue, haptics: Haptics? = nil, habits: PlayerHabits = PlayerHabits()) {
    self.habits = habits
    controlSide = habits.hand.side
    self.human = human
    self.haptics = haptics
  }
  private struct Confirmation: Equatable {
    let id = UUID()
    let piece: Piece
  }
  private var confirmation: Confirmation?
  var departingPiece: Piece? { confirmation?.piece }
  @ObservationIgnored private var submission: Task<Void, Never>?
  @ObservationIgnored private var recentDrop: (move: Move, expires: ContinuousClock.Instant)?
  @ObservationIgnored private var lastDragProposal: Move?
  @ObservationIgnored private var lastContact: ContinuousClock.Instant?
  @ObservationIgnored private var lastMagnet: ContinuousClock.Instant?
  private struct GhostDrag {
    let grabOffset: CGPoint
  }

  private var ghostDrag: GhostDrag?
  private(set) var pose: PiecePose?
  var selected: Orientation? { pose?.facing }

  func pose(for facing: Orientation) -> PiecePose {
    if let pose, pose.facing == facing { return pose }
    return PiecePose(facing)
  }

  private func align(_ facing: Orientation) {
    if pose == nil { controlSide = habits.hand.side }
    if selected != facing { pose = PiecePose(facing) }
  }
  private(set) var preview: Move?
  private(set) var blocked: Move?
  private(set) var reminder: RuleReminder?

  func dismissReminder(_ notice: RuleReminder) {
    if reminder == notice { reminder = nil }
  }

  private func attempted(_ move: Move, in position: Position, thumb: ThumbSide? = nil) {
    let previousHand = habits.hand
    if let thumb { habits.hand.record(thumb) }
    let previous = habits.guidance
    let mistake = position.violation(for: move, as: human)
    reminder = habits.guidance.attempt(mistake).map { RuleReminder(problem: $0) }
    if previous != habits.guidance || previousHand != habits.hand { saveHabits?() }
  }

  func reconcile(from before: Position, to after: Position) {
    endTour()
    lastDragProposal = nil
    let displaced = preview.flatMap { move -> Move? in
      guard before.canPlace(move, for: human), !after.canPlace(move, for: human) else { return nil }
      return move
    }
    if after[human].isOut || after.isFinished {
      cancel()
    } else if displaced != nil && !followingTouch {
      cancel()
      blocked = displaced
      haptics?.play(.blockedPlan)
    }
  }

  func clearBlockedMove() { blocked = nil }
  private(set) var lift: Lift?
  @ObservationIgnored private var itinerary: [Move] = []
  private(set) var candidate: Candidate?
  private(set) var method: PlacementMethod = .tap

  struct Candidate: Equatable {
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

  func interruptInput() {
    if followingTouch { cancel() } else { cancelSubmission() }
  }

  private func cancelSubmission() {
    submission?.cancel()
    submission = nil
    confirmation = nil
  }

  func cancel() {
    cancelSubmission()
    adjusting = false
    method = .tap
    endTour()
    ghostDrag = nil
    pose = nil
    recentDrop = nil
    reminder = nil
    blocked = nil
    preview = nil
    lift = nil
    lastContact = nil
    lastMagnet = nil
    lastDragProposal = nil
  }

  func trayFacing(_ piece: Piece) -> Orientation {
    if let selected, selected.piece == piece { return selected }
    return habits.orientations.preferred(for: piece)
  }

  func select(_ piece: Piece, in position: Position) {
    guard !followingTouch, !position[human].isOut, position[human].inventory.contains(piece) else {
      return
    }
    if selected?.piece == piece && lift?.returning != true {
      rotate(in: position)
    } else {
      let retry = selected == nil || lift?.returning == true ? recentDrop : nil
      cancel()
      if retry?.move.piece == piece { recentDrop = retry }
      haptics?.play(.lift)
      align(trayFacing(piece))
    }
  }

  func rotate(in position: Position) {
    guard pose != nil, !followingTouch else { return }
    haptics?.play(.rotate)
    pose?.rotate()
    centerPreview(in: position)
  }

  func flip(in position: Position) {
    guard pose != nil, !followingTouch else { return }
    haptics?.play(.flip)
    pose?.mirror()
    centerPreview(in: position)
  }

  private func centerPreview(in position: Position) {
    endTour()
    guard let preview else { return }
    let middle = Cell(
      row: preview.origin.row + preview.orientation.height / 2,
      column: preview.origin.column + preview.orientation.width / 2)
    center(on: middle, in: position, using: method)
  }

  func target(_ cell: Cell, in position: Position, using method: PlacementMethod = .tap) {
    guard selected != nil, cell.isOnBoard else { return }
    center(on: cell, in: position, using: method)
    if let preview { attempted(preview, in: position) }
  }

  private func center(on cell: Cell, in position: Position, using method: PlacementMethod) {
    guard let selected, cell.isOnBoard else { return }
    self.method = method
    let origin = Cell(
      row: min(Cell.boardSize - selected.height, max(0, cell.row - selected.height / 2)),
      column: min(Cell.boardSize - selected.width, max(0, cell.column - selected.width / 2)))
    show(Move(orientation: selected, origin: origin), in: position)
  }

  func anchoredMove(covering cell: Cell) -> Move? {
    guard cell.isOnBoard, let selected else { return nil }
    let anchors = selected.cells.prefix(preview == nil ? selected.cells.count : 1)
    for anchor in anchors {
      let origin = Cell(row: cell.row - anchor.row, column: cell.column - anchor.column)
      let move = Move(orientation: selected, origin: origin)
      if move.isOnBoard { return move }
    }
    return nil
  }

  @discardableResult
  func inspect(_ cell: Cell, in position: Position) -> Bool {
    guard let proposed = anchoredMove(covering: cell) else { return false }
    if proposed != preview {
      method = .locator
      show(proposed, in: position, assist: false)
    }
    attempted(proposed, in: position)
    return true
  }

  func show(_ proposal: Move, in position: Position, assist: Bool = true) {
    if followingTouch && lastDragProposal == proposal { return }
    if followingTouch {
      if let previous = lastDragProposal, previous.origin != proposal.origin {
        haptics?.play(.cell)
      }
      if atEdge(proposal), lastDragProposal.map(atEdge) != true {
        haptics?.play(.edge)
      }
    }
    endTour()
    lastDragProposal = followingTouch ? proposal : nil
    let result = assist ? position.assistedMove(near: proposal, for: human) ?? proposal : proposal
    guard preview != result else { return }
    let wasLegal = preview.map { position.canPlace($0, for: human) }
    if position.canPlace(result, for: human) {
      if !followingTouch {
        snap()
      } else if wasLegal != true {
        registerSnap(last: &lastContact)
      } else if result != proposal {
        registerSnap(last: &lastMagnet)
      }
    } else if wasLegal != false {
      haptics?.play(.illegal)
    }
    align(result.orientation)
    preview = result
    #if DEBUG
      let destination = result.origin
      MotionTrace.current?.mark(
        "preview", .magnet,
        detail:
          "\(destination.row) \(destination.column) \(position.canPlace(result, for: human)) \(proposal != result) \(position.turn == human ? "turn" : "plan")"
      )
    #endif
  }

  private func atEdge(_ move: Move) -> Bool {
    move.origin.row == 0 || move.origin.column == 0
      || move.origin.row + move.orientation.height == Cell.boardSize
      || move.origin.column + move.orientation.width == Cell.boardSize
  }

  private func snap() {
    snaps += 1
    haptics?.play(.snap)
  }

  private func registerSnap(last: inout ContinuousClock.Instant?) {
    let now = ContinuousClock.now
    guard last.map({ now - $0 >= .milliseconds(85) }) ?? true else { return }
    last = now
    snap()
  }

  func step(_ direction: Step, in position: Position? = nil) {
    guard let preview else { return }
    let next = Cell(
      row: preview.origin.row + direction.delta.row,
      column: preview.origin.column + direction.delta.column)
    let move = Move(orientation: preview.orientation, origin: next)
    if move.isOnBoard {
      endTour()
      self.preview = move
      if let position { attempted(move, in: position) }
      if let position, !position.canPlace(move, for: human) {
        haptics?.play(.illegal)
      } else {
        snap()
      }
    } else {
      haptics?.play(.edge)
    }
  }

  func cycle(_ options: PlayOptions, side: CGFloat, forward: Bool = true) {
    guard let selected, !followingTouch else { return }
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
    method = .locator
    reminder = nil
    recentDrop = nil
    candidate = Candidate(number: next + 1, count: count, turned: selected != move.orientation)
    align(move.orientation)
    if preview != move { snap() }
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
    trace.point = point
    ghostDrag = GhostDrag(grabOffset: grabOffset)
  }

  func dragPreview(to point: CGPoint, side: CGFloat, position: Position) {
    guard let ghostDrag, let selected else { return }
    trace.point = point
    let unit = viewport.unit(side)
    let row = Int(((point.y - viewport.offset.y - ghostDrag.grabOffset.y) / unit).rounded())
    let column = Int(((point.x - viewport.offset.x - ghostDrag.grabOffset.x) / unit).rounded())
    let origin = Cell(
      row: min(Cell.boardSize - selected.height, max(0, row)),
      column: min(Cell.boardSize - selected.width, max(0, column)))
    show(Move(orientation: selected, origin: origin), in: position)
  }

  func endPreviewDrag(in position: Position? = nil) {
    if ghostDrag != nil, let position, let preview { attempted(preview, in: position) }
    ghostDrag = nil
    lastDragProposal = nil
  }

  func followEdge(board: CGRect, position: Position, elapsed: Double = 1.0 / 60) {
    guard submission == nil else { return }
    if movingPreview {
      let point = trace.point
      let edge = CGPoint(
        x: min(board.width, max(0, point.x)), y: min(board.height, max(0, point.y)))
      let next = viewport.following(edge, side: board.width, elapsed: elapsed)
      if next != viewport {
        viewport = next
        dragPreview(to: point, side: board.width, position: position)
      }
    } else {
      followFinger(board: board, position: position, elapsed: elapsed)
    }
  }

  func drag(
    facing: Orientation, source: CGPoint, finger: CGPoint, board: CGRect, position: Position,
    thumb: ThumbSide? = nil
  ) {
    guard !position[human].isOut, position[human].inventory.contains(facing.piece),
      !movingPreview, !isDragging || lift?.facing == facing
    else { return }
    if !isDragging {
      endTour()
      preview = nil
      lastDragProposal = nil
      blocked = nil
      haptics?.play(.lift)
      if recentDrop?.move.orientation != facing { recentDrop = nil }
      lift = Lift(
        facing: facing, source: source, beganWhilePlanning: position.turn != human, thumb: thumb,
        preference: habits.lift)
      align(facing)
    }
    trace.point = CGPoint(x: finger.x - board.minX, y: finger.y - board.minY)
    followFinger(board: board, position: position)
  }

  enum Release {
    case drop(at: CGPoint, board: CGRect)
    case confirm(side: CGFloat)
  }

  @discardableResult
  func submit(_ release: Release, to model: GameModel) -> Task<Void, Never>? {
    guard submission == nil || submission?.isCancelled == true, model.canPrepare,
      model.draft === self, let match = model.match
    else { return nil }
    let id = match.id
    let seed = match.moveSeed
    let pending: Confirmation?
    switch release {
    case .drop(let finger, let board):
      guard isDragging else { return nil }
      guard model.humanTurn, lift?.beganWhilePlanning == false, let preview,
        match.board.canPlace(preview, for: human)
      else {
        drop(at: finger, board: board, to: model)
        return nil
      }
      pending = nil
    case .confirm(let side):
      guard model.humanTurn, !followingTouch, let preview else { return nil }
      pending =
        !needsReveal(side: side) && match.board.canPlace(preview, for: human)
        ? Confirmation(piece: preview.piece) : nil
    }
    confirmation = pending
    let target = preview
    let pickup = lift
    #if DEBUG
      MotionTrace.current?.mark("released")
    #endif
    submission = Task { [weak self, weak model] in
      await DisplayPulses.nextFrame()
      guard let self else { return }
      if self.confirmation == pending { self.confirmation = nil }
      guard !Task.isCancelled else { return }
      self.submission = nil
      guard let model, model.humanTurn, model.draft === self, model.match?.id == id,
        model.match?.moveSeed == seed, self.preview == target, self.lift == pickup
      else {
        if self.isDragging && self.lift == pickup { self.cancel() }
        return
      }
      switch release {
      case .drop(let finger, let board): self.drop(at: finger, board: board, to: model)
      case .confirm(let side): self.commit(to: model, side: side)
      }
    }
    return submission
  }

  func drop(at finger: CGPoint, board: CGRect, to model: GameModel) {
    guard isDragging, let match = model.match, model.canPrepare, match.human == human else {
      return
    }
    let visible = preview
    trace.point = CGPoint(x: finger.x - board.minX, y: finger.y - board.minY)
    followFinger(board: board, position: match.board)
    guard let visible, visible == preview else {
      reject()
      return
    }
    let planning = lift?.beganWhilePlanning == true || !model.humanTurn
    let legal = match.board.canPlace(visible, for: human)
    if !legal || planning {
      attempted(visible, in: match.board, thumb: lift?.thumb)
      let measurable = geometry(side: board.width).canMeasureLift(of: visible, at: trace.point)
      recentDrop =
        measurable && (legal || !planning)
        ? (visible, .now + .seconds(planning ? 45 : 12)) : nil
    }
    if planning {
      guard legal, !needsReveal(side: board.width) else {
        reject()
        return
      }
      haptics?.play(.plan)
      method = .drag
      lift = nil
      lastDragProposal = nil
      return
    }
    commit(to: model, side: board.width)
  }

  func geometry(side: CGFloat) -> DragGeometry {
    DragGeometry(viewport: viewport, side: side, preference: lift?.preference ?? habits.lift)
  }

  func followFinger(board: CGRect, position: Position, elapsed: Double? = nil) {
    guard let lift, !lift.returning else { return }
    let point = trace.point
    let side = board.width
    if let elapsed, preview != nil {
      let edge = CGPoint(x: point.x, y: min(side, point.y))
      viewport = viewport.following(edge, side: side, elapsed: elapsed)
    }
    let geometry = geometry(side: side)
    guard let move = geometry.proposal(at: point, facing: lift.facing) else {
      if lastDragProposal != nil { haptics?.play(.edge) }
      lastDragProposal = nil
      preview = nil
      return
    }
    show(move, in: position)
    if needsReveal(side: side) { reveal(side: side) }
  }

  func reject() {
    rejections += 1
    haptics?.play(.springBack)
    if isDragging {
      lift?.returning = true
      preview = nil
    }
  }

  func returned() {
    guard lift?.returning == true else { return }
    let retry = recentDrop
    let notice = reminder
    cancel()
    recentDrop = retry
    reminder = notice
  }

  func learnPlacement(_ move: Move, using method: PlacementMethod) {
    if method == .drag, let thumb = lift?.thumb { habits.hand.record(thumb) }
    habits.guidance = .clear
    habits.orientations.record(move.orientation)
    if let recentDrop, .now <= recentDrop.expires, method != .locator, viewport.scale == 1 {
      habits.lift.recordCorrection(from: recentDrop.move, to: move)
    }
  }

  func needsReveal(side: CGFloat) -> Bool {
    guard let preview else { return false }
    return !viewport.shows(preview, side: side)
  }

  func reveal(side: CGFloat) {
    if let preview { viewport = viewport.revealing(preview, side: side) }
  }

  func commit(to model: GameModel, side: CGFloat) {
    #if DEBUG
      let interval = TurnSignposts.begin("Drop")
      defer { interval?.end() }
    #endif
    guard model.humanTurn, model.match?.human == human else { return }
    if needsReveal(side: side) {
      if isDragging { reject() } else { reveal(side: side) }
      return
    }
    guard let preview, model.place(preview, using: isDragging ? .drag : method) else {
      reject()
      return
    }
    if model.draft !== self { cancel() }
  }
}
