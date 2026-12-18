import KadoRules
import SwiftUI

struct ActionStrip: View {
  let model: GameModel
  let match: Match
  let draft: PlacementModel
  let layout: PlayLayout
  @State private var adjusting = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Group {
      if match.isOver {
        Text(Words.results).font(.headline)
      } else if model.humanOut {
        HStack(spacing: 10) {
          Text(Words.noMoves).font(.subheadline.bold()).compactLine()
          Spacer(minLength: 0)
          Button {
            model.skipToResult()
          } label: {
            Text(Words.skip).foregroundStyle(.white)
          }
          .buttonStyle(.glassProminent).tint(Palette.tint)
          .disabled(model.skipping).accessibilityIdentifier("game.skip")
        }
        .padding(.leading, 16)
        .padding(.trailing, 5)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: .capsule)
      } else if let thinker = model.thinking {
        thinking(thinker)
      } else if let facing = draft.selected {
        VStack(spacing: 2) {
          if draft.needsReveal(side: layout.side) {
            Text(Words.offscreen).font(.caption.bold())
          } else if let preview = draft.preview,
            let violation = match.position.violation(for: preview)
          {
            Text(Words.reason(violation)).font(.caption.bold()).foregroundStyle(Palette.warning)
              .accessibilityIdentifier("piece.reason")
          } else if let candidate = draft.candidate {
            HStack {
              if candidate.turned { Text(Words.turnedForFit) }
              Text(Words.candidateNumber(candidate.number, candidate.count)).monospacedDigit()
            }.font(.caption.bold()).accessibilityElement(children: .combine)
          } else if let lesson = model.lesson, layout.controls >= 61 {
            Text(lesson.title).font(.caption.bold()).foregroundStyle(Palette.primaryText)
              .compactLine()
          }
          controls(for: facing)
        }
      } else {
        HStack(spacing: 8) {
          Image(systemName: model.lesson?.symbol ?? "hand.tap")
          Text(model.lesson?.title ?? Words.choose).compactLine()
        }
        .font(.subheadline.bold())
        .foregroundStyle(model.lesson == nil ? Palette.muted : Palette.primaryText)
        .accessibilityIdentifier("game.prompt")
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: layout.controls)
  }

  private func thinking(_ player: Player) -> some View {
    HStack(spacing: 12) {
      SeatName(player: player, table: match.table)
      Text(Words.thinking).font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
      if !reduceMotion { ProgressView().tint(player.pigment).controlSize(.small) }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("game.thinking")
  }

  private func controls(for facing: Orientation) -> some View {
    let previewing = draft.preview != nil && !draft.isDragging
    return HStack(spacing: layout.side < 370 ? 2 : 4) {
      GlassControl(title: Words.cancel, symbol: "xmark") { draft.cancel() }
        .accessibilityIdentifier("piece.cancel")
      Spacer(minLength: 0)
      GlassControl(title: Words.rotate, symbol: "rotate.right") {
        withAnimation(reduceMotion ? nil : .settle) { draft.rotate(in: match.position) }
      }
      .accessibilityIdentifier("piece.rotate")
      PieceSource(
        facing: facing, model: model, draft: draft,
        position: match.position, layout: layout, selectedArea: true,
        available: match.options.contains(facing.piece)
      )
      .frame(maxWidth: 110, maxHeight: 92)
      .accessibilityIdentifier("piece.selected")
      GlassControl(
        title: Words.flip, symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right"
      ) {
        withAnimation(reduceMotion ? nil : .settle) { draft.flip(in: match.position) }
      }
      .accessibilityIdentifier("piece.flip")
      Spacer(minLength: 0)
      GlassControl(title: previewing ? Words.nextPosition : Words.cycle, symbol: "scope") {
        draft.cycle(match.options, side: layout.side)
      }
      .accessibilityIdentifier("piece.locate")
      .disabled(!match.options.contains(facing.piece))
      if previewing {
        GlassControl(title: Words.adjust, symbol: "arrow.up.and.down.and.arrow.left.and.right") {
          adjusting = true
        }
        .accessibilityIdentifier("piece.adjust")
        .popover(isPresented: $adjusting) {
          NudgePad(draft: draft).presentationCompactAdaptation(.popover)
        }
        if draft.needsReveal(side: layout.side) {
          GlassControl(title: Words.returnToPreview, symbol: "viewfinder", prominent: true) {
            withAnimation(reduceMotion ? nil : .slide) { draft.reveal(side: layout.side) }
          }
          .accessibilityIdentifier("piece.reveal")
        } else {
          let legal = draft.preview.map(match.position.isLegal) == true
          GlassControl(title: Words.place, symbol: "checkmark", prominent: legal) {
            draft.commit(to: model, side: layout.side)
          }
          .accessibilityIdentifier("piece.confirm")
          .disabled(!legal)
        }
      }
    }
    .disabled(!model.humanTurn)
  }
}

private struct NudgePad: View {
  let draft: PlacementModel

  var body: some View {
    VStack(spacing: 0) {
      button(.up, "chevron.up")
      HStack(spacing: 32) {
        button(.left, "chevron.left")
        button(.right, "chevron.right")
      }
      button(.down, "chevron.down")
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 4)
  }

  private func button(_ direction: Step, _ symbol: String) -> some View {
    Button {
      draft.step(direction)
    } label: {
      Image(systemName: symbol).font(.headline.bold())
        .frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .accessibilityLabel(Words.label(direction))
  }
}

extension Lesson {
  fileprivate var title: String {
    switch self {
    case .start: Words.startHint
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
