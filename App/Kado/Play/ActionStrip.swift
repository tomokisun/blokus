import KadoRules
import SwiftUI

struct ActionStrip: View {
  let model: GameModel
  let match: Match
  let draft: PlacementModel
  let layout: PlayLayout
  let showMoves: () -> Void
  @State private var announcing: Int?
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.reduceGameMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if draft.departingPiece != nil {
        Color.clear.allowsHitTesting(false).accessibilityHidden(true)
      } else if let reason = match.skippableExit {
        PlayoutNotice(model: model, reason: reason, stacked: false)
          .transition(.stripExchange)
      } else if match.isOver || match.board.isFinished {
        Text(match.humanExit ?? Words.results).font(.headline).multilineTextAlignment(.center)
          .transition(.stripExchange)
      } else if draft.blocked != nil {
        Label(Words.planBlocked, systemImage: "clock.badge.xmark")
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Words.planBlocked)
          .foregroundStyle(Palette.muted).font(.subheadline.weight(.medium))
          .lineLimit(2).minimumScaleFactor(0.8).accessibilityIdentifier("plan.blocked")
          .transition(.stripExchange)
      } else if let reminder = draft.reminder,
        draft.selected == nil || draft.lift?.returning == true
      {
        Text(Words.reason(reminder.problem))
          .font(.subheadline.bold()).foregroundStyle(Palette.warning)
          .multilineTextAlignment(.center).accessibilityIdentifier("piece.reason")
          .transition(.stripExchange)
      } else if let facing = draft.selected, draft.lift?.returning != true {
        VStack(spacing: 2) {
          selectionTitle(for: facing)
            .id(model.planning)
            .transition(.stripExchange)
          controls(for: facing)
            .frame(minHeight: 44, maxHeight: textSize.isAccessibilitySize ? 54 : layout.controls)
        }
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.75)
        .transition(.stripExchange)
      } else if let thinker = model.thinking {
        if match.history.last?.player != match.human || announcing == match.history.count {
          thinking(thinker)
            .transition(.stripExchange)
        }
      } else {
        let solo = match.latestSoloMove
        let inline = solo != nil && layout.controls < 90
        let row =
          inline ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 2))
        row {
          if let solo {
            RecentReplies(human: match.human, replies: [solo], action: showMoves)
          } else if layout.controls >= 80 && textSize < .xxLarge && !match.replies.isEmpty {
            RecentReplies(human: match.human, replies: match.replies, action: showMoves)
          }
          HStack(spacing: 8) {
            if !textSize.isAccessibilitySize {
              Image(systemName: model.lesson?.symbol ?? "hand.tap").accessibilityHidden(true)
            }
            Text(model.lesson?.title ?? Words.choose)
              .multilineTextAlignment(.center)
              .lineLimit(3)
              .minimumScaleFactor(0.78)
          }
          .font(textSize.isAccessibilitySize ? .footnote.bold() : .subheadline.bold())
          .foregroundStyle(model.lesson == nil ? Palette.muted : match.human.accent)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("game.prompt")
        }
        .transition(.stripExchange)
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: layout.controls)
    .animation(Motion.dissolve.animation, value: draft.departingPiece)
    .animation(Motion.dissolve.animation, value: draft.selected != nil)
    .animation(Motion.dissolve.animation, value: draft.lift?.returning ?? false)
    .animation(Motion.dissolve.animation, value: draft.blocked)
    .animation(Motion.dissolve.animation, value: draft.reminder?.problem)
    .animation(Motion.dissolve.animation, value: model.thinking)
    .animation(Motion.dissolve.animation, value: announcing)
    .task(id: match.history.count) {
      guard match.history.last?.player == match.human, !match.isHumanTurn else { return }
      do { try await Task.sleep(for: Rhythm.hurryControl) } catch { return }
      announcing = match.history.count
    }
    .animation(Motion.dissolve.animation, value: match.skippableExit)
  }

  @ViewBuilder
  private func selectionTitle(for facing: Orientation) -> some View {
    if draft.needsReveal(side: layout.side) {
      Text(Words.offscreen).font(.caption.bold())
    } else if let reminder = draft.reminder, let preview = draft.preview,
      match.board.violation(for: preview, as: match.human) == reminder.problem
    {
      Text(Words.reason(reminder.problem)).font(.caption.bold()).foregroundStyle(
        Palette.warning
      )
      .accessibilityIdentifier("piece.reason")
    } else if draft.preview == nil,
      let help = Words.instruction(for: match.options.fit(of: facing))
    {
      Text(help).font(.caption.bold()).foregroundStyle(Palette.warning)
        .accessibilityIdentifier("piece.reason")
    } else if let preview = draft.preview, !match.board.canPlace(preview, for: match.human) {
      Text(Words.invalid).font(.caption.bold()).foregroundStyle(Palette.warning)
        .accessibilityIdentifier("piece.invalid")
    } else if model.planning {
      Group {
        if draft.preview == nil {
          Label(Words.planPrompt, systemImage: "clock")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Words.planPrompt)
        } else {
          Label(draft.isDragging ? Words.planRelease : Words.planning, systemImage: "clock")
            .accessibilityRepresentation { EmptyView() }
        }
      }
      .font(.caption.bold()).foregroundStyle(match.human.accent)
    } else if draft.isDragging && draft.preview == nil {
      Text(model.lesson?.title ?? Words.dragPrompt)
        .font(.caption.bold()).foregroundStyle(match.human.accent)
    } else if draft.followingTouch && draft.preview != nil {
      Text(draft.isDragging ? Words.releasePrompt : Words.valid)
        .font(.caption.bold()).foregroundStyle(match.human.accent)
    } else if let candidate = draft.candidate {
      HStack {
        if candidate.turned {
          Text(Words.turnedForFit)
        } else if model.teaches(draft.method) {
          Text(Words.confirmPrompt).accessibilityLabel(Words.spokenConfirm)
        }
        Text(
          textSize.isAccessibilitySize
            ? Words.progress(candidate.number, candidate.count)
            : Words.candidateNumber(candidate.number, candidate.count)
        ).monospacedDigit()
      }.font(.caption.bold()).accessibilityElement(children: .combine)
    } else if draft.preview != nil {
      Text(model.teaches(draft.method) ? Words.confirmPrompt : Words.valid)
        .font(.caption.bold()).foregroundStyle(match.human.accent)
        .accessibilityLabel(model.teaches(draft.method) ? Words.spokenConfirm : Words.valid)
        .accessibilityIdentifier("piece.confirmHint")
    } else if model.teaches(.tap) {
      Text(Words.tapPrompt).font(.caption.bold()).foregroundStyle(match.human.accent)
    } else if model.teaches(.locator) {
      Label(Words.scopePrompt, systemImage: "scope").font(.caption.bold())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Words.scopePrompt)
        .foregroundStyle(match.human.accent)
    } else if let lesson = model.lesson {
      Text(lesson.title).font(.caption.bold()).foregroundStyle(match.human.accent)
    } else if model.teaches(.drag) {
      Text(Words.dragPrompt).font(.caption.bold()).foregroundStyle(match.human.accent)
    } else {
      Text(Words.label(facing.piece)).font(.caption.bold()).foregroundStyle(Palette.muted)
    }
  }

  private func thinking(_ player: Player) -> some View {
    Button(action: model.hurry) {
      HStack(spacing: 10) {
        ZStack {
          ColorMark(player: player)
            .id(player)
            .transition(.opacity)
        }
        Text(Words.thinking).font(.subheadline.weight(.medium))
        Image(systemName: "forward.fill").font(.caption.bold())
      }
      .foregroundStyle(Palette.muted)
      .padding(.horizontal, 14).frame(minHeight: 44)
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      [match.table.name(for: player), Words.thinking, Words.hurry].joined(
        separator: Words.listSeparator)
    )
    .accessibilityHint(Words.planHint)
    .accessibilityIdentifier("game.thinking")
  }

  private func controls(for facing: Orientation) -> some View {
    placementButtons(for: facing)
      .glassEffect(.regular, in: .rect(cornerRadius: 23))
  }

  private func placementButtons(for facing: Orientation) -> some View {
    let tools = PlacementTool.row(
      thumb: draft.controlSide, previewing: draft.preview != nil && !draft.isDragging,
      planning: model.planning, offscreen: draft.needsReveal(side: layout.side))
    return HStack(spacing: layout.side < 370 ? 2 : 4) {
      ForEach(tools, id: \.self) { tool in
        control(tool, facing: facing)
          .transition(.stripExchange)
      }
    }
    .disabled(!model.canPrepare)
  }

  @ViewBuilder
  private func control(_ tool: PlacementTool, facing: Orientation) -> some View {
    switch tool {
    case .cancel:
      PlacementControl(title: Words.cancel, symbol: "xmark") { draft.cancel() }
        .accessibilityIdentifier("piece.cancel")
    case .rotate:
      PlacementControl(title: Words.rotate, symbol: "rotate.right") {
        withAnimation(Motion.turn.animation(reduced: reduceMotion)) {
          draft.rotate(in: match.board)
        }
      }
      .accessibilityIdentifier("piece.rotate")
    case .selected:
      PieceSource(
        pose: draft.pose(for: facing), lifted: draft.lift?.facing.piece == facing.piece,
        model: model, draft: draft,
        layout: layout, selectedArea: true,
        available: match.options.contains(facing.piece)
      )
      .frame(maxWidth: 110, maxHeight: 92)
      .frame(maxWidth: .infinity)
      .accessibilityIdentifier("piece.selected")
    case .flip:
      PlacementControl(
        title: Words.flip, symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right"
      ) {
        withAnimation(Motion.turn.animation(reduced: reduceMotion)) { draft.flip(in: match.board) }
      }
      .accessibilityIdentifier("piece.flip")
    case .locate:
      let browsing = draft.preview != nil && !draft.isDragging
      PlacementControl(title: browsing ? Words.nextPosition : Words.cycle, symbol: "scope") {
        draft.cycle(match.options, side: layout.side)
      }
      .accessibilityIdentifier("piece.locate")
      .disabled(!match.options.contains(facing.piece))
    case .adjust:
      PlacementControl(title: Words.adjust, symbol: "arrow.up.and.down.and.arrow.left.and.right") {
        draft.adjusting.toggle()
      }
      .accessibilityAddTraits(draft.adjusting ? .isSelected : [])
      .accessibilityIdentifier("piece.adjust")
    case .reveal:
      PlacementControl(title: Words.returnToPreview, symbol: "viewfinder", prominent: true) {
        withAnimation(reduceMotion ? nil : Motion.travel.animation) {
          draft.reveal(side: layout.side)
        }
      }
      .accessibilityIdentifier("piece.reveal")
    case .hurry:
      PlacementControl(title: Words.hurry, symbol: "forward.fill", action: model.hurry)
        .accessibilityIdentifier("plan.hurry")
    case .confirm:
      let legal = draft.preview.map(match.board.isLegal) == true
      PlacementControl(title: Words.place, symbol: "checkmark", prominent: legal) {
        draft.submit(.confirm(side: layout.side), to: model)
      }
      .accessibilityRemoveTraits(.isSelected)
      .accessibilityIdentifier("piece.confirm")
      .disabled(!legal)
    }
  }
}

private struct PlacementControl: View {
  let title: String
  let symbol: String
  var prominent = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 17, weight: .semibold, design: .rounded))
        .foregroundStyle(prominent ? Color.white : Palette.ink)
        .frame(width: 38, height: 38)
        .background(prominent ? Palette.tint : Color.clear, in: Circle())
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }
}

struct PlayoutNotice: View {
  let model: GameModel
  let reason: String
  let stacked: Bool

  var body: some View {
    let layout =
      stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
    layout {
      Text(reason)
        .font(stacked ? .caption.bold() : .subheadline.bold())
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(stacked ? .center : .leading)
        .accessibilityIdentifier("game.exit")
      if !stacked { Spacer(minLength: 0) }
      Button {
        model.skipToResult()
      } label: {
        Text(Words.skip).font(stacked ? .caption.bold() : .subheadline.bold())
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .lineLimit(nil)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
      }
      .buttonStyle(.glassProminent).tint(Palette.tint)
      .fixedSize(horizontal: false, vertical: true)
      .disabled(model.skipping).accessibilityIdentifier("game.skip")
    }
    .frame(maxWidth: .infinity)
    .padding(.leading, 16)
    .padding(.trailing, stacked ? 16 : 5)
    .padding(.vertical, stacked ? 12 : 4)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 24))
  }
}

private struct RecentReplies: View {
  let human: Player
  let replies: [Ply]
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 14) {
        Image(systemName: "clock.arrow.circlepath").font(.footnote.bold()).foregroundStyle(
          Palette.muted)
        ForEach(replies) { ply in
          HStack(spacing: 6) {
            Text(ply.id + 1, format: .number)
              .font(.footnote.monospacedDigit().weight(.semibold))
              .foregroundStyle(Palette.muted)
            PieceTile(orientation: ply.move.orientation, player: ply.player, unit: 7)
              .frame(width: 35, height: 35)
          }
        }
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
      }
      .padding(.horizontal, 18)
      .frame(minHeight: 40)
      .background(Palette.surface, in: Capsule())
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(replies.first?.player == human ? Words.lastMove : Words.recentTurns)
    .accessibilityValue(replies.map(\.spoken).joined(separator: Words.sentenceSeparator))
    .accessibilityIdentifier("game.replies")
  }
}

struct NudgePad: View {
  let draft: PlacementModel
  let position: Position

  var body: some View {
    VStack(spacing: 0) {
      button(.up, "chevron.up")
      HStack(spacing: 16) {
        button(.left, "chevron.left")
        GlassControl(title: Words.tray, symbol: "square.grid.3x3") { draft.adjusting = false }
          .accessibilityIdentifier("piece.tray")
        button(.right, "chevron.right")
      }
      button(.down, "chevron.down")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22))
  }

  private func button(_ direction: Step, _ symbol: String) -> some View {
    GlassControl(title: Words.label(direction), symbol: symbol) {
      draft.step(direction, in: position)
    }
  }
}

extension Lesson {
  fileprivate var title: String {
    switch self {
    case .start: Words.dragStart
    case .corner: Words.cornerHint
    case .edge: Words.edgeHint
    }
  }
  fileprivate var symbol: String {
    switch self {
    case .start: "arrow.down.left"
    case .corner: "square.on.square"
    case .edge: "rectangle.split.2x1"
    }
  }
}
