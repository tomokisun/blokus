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
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @Environment(\.colorSchemeContrast) private var contrast

  private var step: CGFloat { draft.viewport.unit(side) }
  private var border: RoundedRectangle { RoundedRectangle(cornerRadius: side / 40) }

  var body: some View {
    BoardTouches(
      draft: draft, position: match.board, enabled: enabled, reduceMotion: reduceMotion
    )
    .frame(width: side, height: side)
    .background(alignment: .topLeading) {
      boardSurface
        .frame(width: step * 20, height: step * 20)
        .offset(x: draft.viewport.offset.x, y: draft.viewport.offset.y)
        .accessibilityHidden(true)
    }
    .clipShape(border)
    .overlay(alignment: .topLeading) {
      if enabled, draft.followingTouch, let move = draft.preview {
        DragBadge(
          human: match.human,
          geometry: DragGeometry(viewport: draft.viewport, side: side),
          move: move, legal: match.board.isLegal(move), trace: draft.trace)
      }
    }
    .overlay {
      border.strokeBorder(.black.opacity(0.10), lineWidth: 0.7)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .contentShape([.interaction, .accessibility], Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityIdentifier("board")
    .accessibilityLabel(Words.board)
    .accessibilityValue(spokenPosition)
    .accessibilityHint(
      match.isOver ? Words.explore : (draft.selected == nil ? Words.boardHint : Words.cycleHint)
    )
    .accessibilityAction(named: Text(Words.explore), explore)
    .accessibilityAdjustableAction { direction in
      guard enabled else { return }
      draft.cycle(match.options, side: side, forward: direction == .increment)
    }
    .accessibilityAction(named: Text(Words.cycle)) {
      if enabled { draft.cycle(match.options, side: side) }
    }
    .accessibilityAction(named: Text(Words.zoom)) {
      let focus = draft.preview.map { draft.viewport.frame(of: $0, side: side) }
      let anchor = CGPoint(x: focus?.midX ?? side / 2, y: focus?.midY ?? side / 2)
      draft.viewport = draft.viewport.zoomed(to: 2.5, around: anchor, now: anchor, side: side)
      draft.reveal(side: side)
    }
    .accessibilityAction(named: Text(Words.zoomReset)) { draft.viewport = BoardViewport() }
    .onChange(of: draft.preview) { _, preview in
      if let preview, !draft.followingTouch {
        draft.viewport = draft.viewport.revealing(preview, side: side)
      }
    }
  }

  private var spokenPosition: String {
    if let move = draft.preview {
      return match.describe(move, candidate: draft.candidate)
    }
    if let facing = draft.selected {
      return [
        Words.label(facing.piece), Words.choices(match.options[facing.piece].count),
        Words.instruction(for: match.options.fit(of: facing)),
      ].compactMap { $0 }.joined(separator: ", ")
    }
    let turn = match.board.turn.map { match.table.name(for: $0) } ?? Words.results
    return [turn, match.history.last?.spoken].compactMap { $0 }.joined(separator: ", ")
  }

  private var boardSurface: some View {
    ZStack(alignment: .topLeading) {
      GridPaper(increased: contrast == .increased)
      ForEach(Player.allCases, id: \.self) { player in
        if match.board[player].cells.isEmpty {
          let corner = match.perspective.screen(player.start)
          StartSquare(player: player, size: step)
            .offset(x: CGFloat(corner.column) * step, y: CGFloat(corner.row) * step)
        }
      }
      if enabled && hints && !match.humanState.cells.isEmpty {
        ForEach(Array(match.humanState.openCorners), id: \.self) { corner in
          Circle().fill(match.human.accent.opacity(contrast == .increased ? 1 : 0.70))
            .scaleEffect(contrast == .increased ? 1.4 : 1)
            .frame(width: step * 0.26, height: step * 0.26)
            .offset(
              x: (CGFloat(corner.column) + 0.37) * step, y: (CGFloat(corner.row) + 0.37) * step)
        }
      }
      ForEach(match.history) { ply in
        PlayedTile(
          ply: ply, unit: step, animate: ply.id >= animatedFrom,
          latest: ply.id == match.history.last?.id, speed: speed, reviewing: match.isOver
        )
        .offset(x: CGFloat(ply.move.origin.column) * step, y: CGFloat(ply.move.origin.row) * step)
      }
      if enabled, let move = draft.preview {
        PieceTile(
          orientation: move.orientation, player: match.human, unit: step,
          ghost: match.board.isLegal(move), showBadge: !draft.followingTouch
        )
        .offset(x: CGFloat(move.origin.column) * step, y: CGFloat(move.origin.row) * step)
      }
    }
    .allowsHitTesting(false)
  }
}

private struct DragBadge: View {
  let human: Player
  let geometry: DragGeometry
  let move: Move
  let legal: Bool
  let trace: TouchTrace

  var body: some View {
    Group {
      if let loupe = geometry.loupe(for: move, avoiding: trace.point) {
        HStack(spacing: 7) {
          PieceTile(orientation: move.orientation, player: human, unit: loupe.unit, mark: false)
          PlacementBadge(player: human, valid: legal, size: 24)
        }
        .frame(width: loupe.frame.width, height: loupe.frame.height)
        .background(Palette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
        .glassEffect(in: .rect(cornerRadius: 16))
        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
        .position(loupe.center)
      } else {
        PlacementBadge(player: human, valid: legal, size: 26)
          .position(geometry.badge(for: move, avoiding: trace.point))
      }
    }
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

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.2)
        .fill(player.pigment.opacity(0.19))
        .strokeBorder(player.pigment, lineWidth: size * 0.09)
      ColorMark(player: player, size: size * 0.47)
    }
    .frame(width: size, height: size)
  }
}

private struct PlayedTile: View {
  let ply: Ply
  let unit: CGFloat
  let animate: Bool
  let latest: Bool
  let speed: ComputerSpeed
  let reviewing: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var settled = false
  @State private var faded = false

  var body: some View {
    let entering = animate && !settled && !reduceMotion
    PieceTile(
      orientation: ply.move.orientation, player: ply.player, unit: unit,
      outlined: latest && (reviewing || (animate && !faded))
    )
    .scaleEffect(entering ? 0.78 : 1)
    .opacity(entering ? 0.2 : 1)
    .task {
      guard animate else { return }
      let landing = speed == .fast ? Animation.easeOut(duration: 0.10) : .settle
      withAnimation(reduceMotion ? nil : landing) { settled = true }
      do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { faded = true }
    }
  }
}
