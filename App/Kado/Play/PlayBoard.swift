import KadoRules
import SwiftUI

struct PlayBoard: View {
  let match: Match
  let draft: PlacementModel
  let side: CGFloat
  let enabled: Bool
  let hints: Bool
  let animatedFrom: Int
  let speed: ComputerSpeed
  let explore: () -> Void
  var model: GameModel?
  var litCorners = 4
  @State private var candidatesReady: Int?
  @State private var previousCorners: CellSet?
  private var planning: Bool { model?.planning == true }
  @Environment(\.reduceGameMotion) private var reduceMotion

  @Environment(\.colorSchemeContrast) private var contrast

  private var step: CGFloat { side / CGFloat(Cell.boardSize) }
  private var border: RoundedRectangle { RoundedRectangle(cornerRadius: side / 40) }

  private var hurry: (() -> Void)? {
    guard let model, planning else { return nil }
    return { model.hurry() }
  }

  private var board: some View {
    BoardTouches(
      draft: draft, position: match.board, enabled: enabled, reduceMotion: reduceMotion,
      hurry: hurry
    )
    .frame(width: side, height: side)
    .background(alignment: .topLeading) {
      boardSurface
        .frame(width: side, height: side)
        .scaleEffect(draft.viewport.scale, anchor: .topLeading)
        .offset(x: draft.viewport.offset.x, y: draft.viewport.offset.y)
        .accessibilityHidden(true)
    }
    .clipShape(border)
    .overlay(alignment: .topLeading) {
      if enabled, draft.followingTouch, let move = draft.preview {
        DragBadge(
          human: match.human,
          geometry: draft.geometry(side: side),
          move: move, legal: match.board.canPlace(move, for: match.human), planning: planning,
          trace: draft.trace)
      }
    }
    .overlay {
      border.strokeBorder(.black.opacity(0.10), lineWidth: 0.7)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  var body: some View {
    board
      .contentShape([.interaction, .accessibility], Rectangle())
      .accessibilityElement(children: .ignore)
      .task(id: match.history.count) {
        guard model != nil else { return }
        if match.isHumanTurn {
          previousCorners = match.humanState.openCorners
          return
        }
        guard match.history.last?.player == match.human else { return }
        let start = ContinuousClock.now
        do {
          try await Task.sleep(until: start + Rhythm.seatChange, clock: .continuous)
          previousCorners = nil
          try await Task.sleep(until: start + Rhythm.firstCandidates, clock: .continuous)
          candidatesReady = match.history.count
        } catch { return }
      }
      .accessibilityIdentifier("board")
      .accessibilityLabel(Words.board)
      .accessibilityValue(spokenPosition)
      .accessibilityHint(boardHint)
      .accessibilityAction(named: Text(Words.explore), explore)
      .planningActions(model: model, draft: draft)
      .accessibilityAdjustableAction { direction in
        guard enabled else { return }
        draft.cycle(match.options, side: side, forward: direction == .increment)
      }
      .accessibilityAction(named: Text(Words.cycle)) {
        if enabled { draft.cycle(match.options, side: side) }
      }
      .accessibilityAction(named: Text(Words.zoom)) {
        if draft.viewport.scale < 2.5 { draft.haptics?.play(.zoomLimit) }
        let focus = draft.preview.map { draft.viewport.frame(of: $0, side: side) }
        let anchor = CGPoint(x: focus?.midX ?? side / 2, y: focus?.midY ?? side / 2)
        draft.viewport = draft.viewport.zoomed(to: 2.5, around: anchor, now: anchor, side: side)
        draft.reveal(side: side)
      }
      .accessibilityAction(named: Text(Words.zoomReset)) {
        if draft.viewport.scale > 1 { draft.haptics?.play(.zoomLimit) }
        draft.viewport = BoardViewport()
      }
      .onChange(of: draft.preview) { _, preview in
        if let preview, !draft.followingTouch {
          draft.viewport = draft.viewport.revealing(preview, side: side)
        }
      }
  }

  private var boardHint: String {
    if match.isOver { return Words.explore }
    if planning { return draft.selected == nil ? Words.hurryHint : Words.planCycle }
    return draft.selected == nil ? Words.boardHint : Words.cycleHint
  }

  private var spokenPosition: String {
    guard draft.viewport.scale > 1 else { return spokenMove }
    let magnification = Double(draft.viewport.scale).formatted(
      .percent.precision(.fractionLength(0)))
    return [spokenMove, Words.zoomLevel(magnification)].joined(separator: Words.listSeparator)
  }

  private var spokenMove: String {
    if let move = draft.preview {
      let state = match.describe(
        move, candidate: draft.candidate, reminder: draft.reminder?.problem)
      return planning ? [Words.planning, state].joined(separator: Words.listSeparator) : state
    }
    if let facing = draft.selected {
      return [
        Words.label(facing.piece), Words.choices(match.options[facing.piece].count),
        Words.instruction(for: match.options.fit(of: facing)),
      ].compactMap { $0 }.joined(separator: Words.listSeparator)
    }
    let turn = match.board.turn.map { match.table.name(for: $0) } ?? Words.results
    return [turn, match.history.last?.spoken].compactMap { $0 }.joined(
      separator: Words.listSeparator)
  }

  private var cornerHints: [Cell] {
    let current = match.humanState.openCorners
    guard planning, match.history.last?.player == match.human, draft.selected == nil,
      let previousCorners
    else { return Array(current) }
    return previousCorners.filter { current.contains($0) }
  }

  private var boardSurface: some View {
    ZStack(alignment: .topLeading) {
      GridPaper(increased: contrast == .increased)
      ForEach(Player.allCases, id: \.self) { player in
        if match.board[player].cells.isEmpty {
          let corner = match.perspective.screen(player.start)
          StartSquare(player: player, size: step, lit: player.rawValue < litCorners)
            .offset(x: CGFloat(corner.column) * step, y: CGFloat(corner.row) * step)
        }
      }
      if enabled && hints {
        let corners = cornerHints
        ZStack(alignment: .topLeading) {
          ForEach(corners, id: \.self) { corner in
            Circle().fill(match.human.accent.opacity(contrast == .increased ? 1 : 0.70))
              .scaleEffect(contrast == .increased ? 1.4 : 1)
              .frame(width: step * 0.26, height: step * 0.26)
              .offset(
                x: (CGFloat(corner.column) + 0.37) * step, y: (CGFloat(corner.row) + 0.37) * step
              )
              .transition(.opacity)
          }
        }
        .frame(width: step * 20, height: step * 20, alignment: .topLeading)
        .animation(Rhythm.shortFade, value: corners)
      }
      HistoryLayer(
        moves: match.history, human: match.human, unit: step, animatedFrom: animatedFrom,
        speed: speed, clearing: model?.clearing == true
      )
      .equatable()
      if let model {
        let ready =
          match.history.last?.player != match.human || candidatesReady == match.history.count
          || model.hurrying || model.chosenReply != nil
        let player = !model.skipping && litCorners == 4 && ready ? model.thinking : nil
        if reduceMotion || player != nil {
          ThinkingLayer(
            model: model, player: player, rival: match.table.rivalSeat == player, unit: step
          )
          .id(reduceMotion ? nil : match.history.count)
          .transition(reduceMotion ? .identity : .opacity.animation(Motion.magnet.animation))
        }
      }
      if enabled {
        PreviewLayer(draft: draft, match: match, unit: step, planning: planning)
      }
    }
    .allowsHitTesting(false)
  }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
  @MainActor fileprivate func planningActions(model: GameModel?, draft: PlacementModel) -> Self {
    guard let model, model.planning else { return self }
    let board = accessibilityAction(named: Text(Words.hurry)) { model.hurry() }
    guard draft.preview != nil else { return board }
    return board.accessibilityAction(named: Text(Words.adjust)) { draft.adjusting = true }
  }
}

private struct DragBadge: View {
  let human: Player
  let geometry: DragGeometry
  let move: Move
  let legal: Bool
  let planning: Bool
  let trace: TouchTrace

  var body: some View {
    let loupe = geometry.loupe(for: move, avoiding: trace.point)
    ZStack(alignment: .topLeading) {
      if let loupe {
        HStack(spacing: 7) {
          PieceTile(orientation: move.orientation, player: human, unit: loupe.unit, mark: false)
          PlacementBadge(player: human, valid: legal, size: 24, planned: planning)
        }
        .frame(width: loupe.frame.width, height: loupe.frame.height)
        .background(Palette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
        .glassEffect(in: .rect(cornerRadius: 16))
        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
        .position(loupe.center)
      } else {
        PlacementBadge(player: human, valid: legal, size: 26, planned: planning)
          .position(geometry.badge(for: move, avoiding: trace.point))
      }
    }
    .animation(Motion.dissolve.animation, value: loupe != nil)
    .animation(Motion.dissolve.animation, value: legal)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private struct GridPaper: View {
  let increased: Bool
  var body: some View {
    Canvas { context, size in
      let step = size.width / CGFloat(Cell.boardSize)
      for index in 1..<Cell.boardSize {
        let origin = step * CGFloat(index)
        var lines = Path()
        lines.move(to: CGPoint(x: origin, y: 0))
        lines.addLine(to: CGPoint(x: origin, y: size.height))
        lines.move(to: CGPoint(x: 0, y: origin))
        lines.addLine(to: CGPoint(x: size.width, y: origin))
        context.stroke(
          lines, with: .color(increased ? Palette.muted : Palette.grid),
          lineWidth: index.isMultiple(of: 5) ? 1.1 : (increased ? 0.9 : 0.6))
      }
    }
    .background(Palette.board.shadow(.inner(color: .black.opacity(0.08), radius: 3, y: 1.5)))
  }
}

private struct StartSquare: View {
  let player: Player
  let size: CGFloat
  let lit: Bool
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.2)
        .fill(player.pigment.opacity(0.19))
        .strokeBorder(player.pigment, lineWidth: size * 0.09)
      ColorMark(player: player, size: size * 0.47)
    }
    .frame(width: size, height: size)
    .opacity(lit ? 1 : 0.10)
    .scaleEffect(lit || reduced ? 1 : 0.63)
    .animation(Motion.lift.animation(reduced: reduced), value: lit)
  }
}
