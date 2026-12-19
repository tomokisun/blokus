import KadoRules
import SwiftUI

struct PieceTray: View {
  let match: Match
  let model: GameModel
  let draft: PlacementModel
  let layout: PlayLayout

  var body: some View {
    let state = match.humanState
    let playable = match.options
    let columns = Array(
      repeating: GridItem(.flexible(), spacing: layout.slotGap), count: PlayLayout.columns)
    LazyVGrid(columns: columns, spacing: layout.slotGap) {
      ForEach(Piece.allCases, id: \.self) { piece in
        Group {
          if state.inventory.contains(piece) {
            let chosen = draft.selected?.piece == piece
            PieceSource(
              pose: draft.pose(for: draft.trayFacing(piece)),
              lifted: draft.lift?.facing.piece == piece,
              model: model, draft: draft,
              layout: layout, selectedArea: false, available: playable.contains(piece)
            )
            .opacity(model.preferences.hints && !playable.contains(piece) ? 0.32 : 1)
            .background {
              RoundedRectangle(cornerRadius: 11)
                .fill(chosen ? match.human.pigment.opacity(0.13) : Palette.surface)
                .strokeBorder(
                  chosen ? match.human.pigment : Palette.line.opacity(0.62),
                  lineWidth: chosen ? 1.5 : 0.55)
            }
            .animation(Motion.dissolve.animation, value: chosen)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("piece.\(piece.rawValue)")
          } else {
            RoundedRectangle(cornerRadius: 11)
              .fill(Palette.ink.opacity(0.028))
              .accessibilityHidden(true)
          }
        }
        .frame(height: layout.slotHeight)
      }
    }
    .disabled(!model.canPrepare)
    .allowsHitTesting(model.canPrepare)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.tray)
  }
}

struct PieceSource: View {
  let pose: PiecePose
  let lifted: Bool
  private var facing: Orientation { pose.facing }
  let model: GameModel
  let draft: PlacementModel
  let layout: PlayLayout
  let selectedArea: Bool
  let available: Bool
  @Environment(\.reduceGameMotion) private var reduceMotion
  @GestureState private var touching = false

  var body: some View {
    GeometryReader { proxy in
      let unit = layout.unit(for: facing, in: proxy.size, selectedArea: selectedArea)
      TurnableTile(
        pose: pose, player: draft.human, unit: unit, mark: selectedArea
      )
      .opacity(lifted ? 0.28 : 1)
      .animation(Motion.dissolve.animation, value: lifted)
      .scaleEffect(touching && !reduceMotion ? 0.94 : 1)
      .opacity(touching && reduceMotion ? 0.72 : 1)
      .animation(Motion.touch.animation(reduced: reduceMotion), value: touching)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
      .gesture(drag(in: proxy.frame(in: .named("playfield"))))
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(
      selectedArea
        ? [Words.selected, Words.label(facing.piece)].joined(separator: Words.listSeparator)
        : Words.label(facing.piece)
    )
    .accessibilityValue(description)
    .accessibilityHint(selectedArea ? Words.rotateHelp : Words.selectHint)
    .accessibilityAction { choose() }
  }

  private var description: String {
    guard available else { return Words.unavailable }
    return selectedArea ? facing.arrangement : Words.size(facing.width, facing.height)
  }

  private func choose() {
    guard model.canPrepare, let live = model.match else { return }
    let motion: Motion = draft.selected?.piece == facing.piece ? .turn : .lift
    withAnimation(motion.animation(reduced: reduceMotion)) {
      draft.select(facing.piece, in: live.board)
    }
  }

  private func drag(in source: CGRect) -> some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .named("playfield"))
      .updating($touching) { _, pressed, _ in
        if !pressed, model.canPrepare { model.haptics.play(.touchDown) }
        pressed = true
      }
      .onChanged { event in
        guard model.canPrepare, let live = model.match else { return }
        if !draft.isDragging && hypot(event.translation.width, event.translation.height) < 5 {
          return
        }
        let slot = selectedArea ? layout.slot(for: facing.piece) : source
        draft.drag(
          facing: facing, source: .init(x: slot.midX, y: slot.midY),
          finger: event.location, board: layout.board, position: live.board,
          thumb: ThumbSide(touch: event.startLocation, in: source, board: layout.board))
      }
      .onEnded { event in
        guard model.canPrepare else { return }
        if draft.isDragging {
          guard draft.lift?.facing.piece == facing.piece else { return }
          draft.submit(.drop(at: event.location, board: layout.board), to: model)
        } else if hypot(event.translation.width, event.translation.height) < 5 {
          choose()
        }
      }
  }
}
