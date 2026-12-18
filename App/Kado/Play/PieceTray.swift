import KadoRules
import SwiftUI

struct PieceTray: View {
  let match: Match
  let model: GameModel
  let draft: PlacementModel
  let layout: PlayLayout

  var body: some View {
    let state = match.position[.blue]
    let playable = match.options
    let columns = Array(repeating: GridItem(.flexible(), spacing: layout.slotGap), count: 7)
    LazyVGrid(columns: columns, spacing: layout.slotGap) {
      ForEach(Piece.allCases, id: \.self) { piece in
        Group {
          if state.inventory.contains(piece) {
            let chosen = draft.selected?.piece == piece
            let facing =
              chosen ? draft.selected ?? piece.initialOrientation : piece.initialOrientation
            PieceSource(
              facing: facing, model: model, draft: draft, position: match.position,
              layout: layout, selectedArea: false, available: playable.contains(piece)
            )
            .opacity(model.preferences.hints && !playable.contains(piece) ? 0.32 : 1)
            .background {
              RoundedRectangle(cornerRadius: 11)
                .fill(chosen ? Player.blue.pigment.opacity(0.13) : Palette.surface)
                .strokeBorder(
                  chosen ? Player.blue.pigment : Palette.line.opacity(0.62),
                  lineWidth: chosen ? 1.5 : 0.55)
            }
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
    .disabled(!model.humanTurn)
    .allowsHitTesting(model.humanTurn)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.tray)
  }
}

struct PieceSource: View {
  let facing: Orientation
  let model: GameModel
  let draft: PlacementModel
  let position: Position
  let layout: PlayLayout
  let selectedArea: Bool
  let available: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { proxy in
      let fit = min(
        (proxy.size.width - 6) / CGFloat(facing.width),
        (proxy.size.height - 6) / CGFloat(facing.height))
      let trayUnit = min(proxy.size.width * 0.285, proxy.size.height * 0.247)
      let unit = max(1, min(fit, selectedArea ? layout.side / 20 : trayUnit))
      PieceTile(orientation: facing, player: .blue, unit: unit, mark: selectedArea)
        .opacity(draft.lift?.facing.piece == facing.piece ? 0.28 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { choose() }
        .gesture(drag(in: proxy.frame(in: .named("playfield"))))
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(
      selectedArea
        ? [Words.selected, Words.label(facing.piece)].joined(separator: ", ")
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
    guard model.humanTurn else { return }
    withAnimation(reduceMotion ? nil : .settle) { draft.select(facing.piece, in: position) }
  }

  private func drag(in source: CGRect) -> some Gesture {
    DragGesture(minimumDistance: 5, coordinateSpace: .named("playfield"))
      .onChanged { event in
        guard model.humanTurn else { return }
        draft.drag(
          facing: facing, source: .init(x: source.midX, y: source.midY),
          finger: event.location, board: layout.board, position: position)
      }
      .onEnded { event in
        guard model.humanTurn, draft.isDragging else { return }
        draft.drag(
          facing: facing, source: .init(x: source.midX, y: source.midY),
          finger: event.location, board: layout.board, position: position)
        draft.commit(to: model, side: layout.side)
      }
  }
}
