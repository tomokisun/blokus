import KadoRules
import SwiftUI

struct CellInspector: View {
  @Bindable var explorer: BoardExplorer
  let draft: PlacementModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let focus = explorer.focus
    VStack(alignment: .leading, spacing: 12) {
      Stepper(Words.row(explorer.row), value: $explorer.row, in: 1...Cell.boardSize)
        .accessibilityIdentifier("cell.row")
      Stepper(Words.column(explorer.column), value: $explorer.column, in: 1...Cell.boardSize)
        .accessibilityIdentifier("cell.column")
      Divider()
      Text(explorer.describe(focus))
        .font(.headline.bold())
        .accessibilityIdentifier("cell.occupant")
      if let ply = explorer.ply(at: focus) {
        Text(ply.move.cells.map(\.spoken).joined(separator: Words.listSeparator))
          .foregroundStyle(Palette.muted)
      }
      if draft.selected != nil, !explorer.match.isOver, !explorer.match.humanState.isOut {
        let fits = draft.anchoredMove(covering: focus) != nil
        Button(Words.tryHere) {
          if draft.inspect(focus, in: explorer.match.board) { dismiss() }
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(Palette.tint)
        .foregroundStyle(.white)
        .disabled(!fits)
        .accessibilityIdentifier("cell.preview")
        if !fits {
          Text(Words.reason(.outOfBounds)).foregroundStyle(Palette.warning)
        }
      }
    }
    .monospacedDigit()
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18))
    .onChange(of: focus) { _, cell in
      AccessibilityNotification.Announcement(explorer.describe(cell)).post()
    }
    Text(Words.neighbors).font(.headline).accessibilityAddTraits(.isHeader)
    ForEach(focus.neighbors, id: \.self) { cell in
      Button {
        explorer.inspect(cell)
      } label: {
        VStack(alignment: .leading, spacing: 3) {
          Text(cell.spoken).font(.subheadline.bold())
          Text(explorer.describe(cell)).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint(Words.explore)
    }
  }
}

struct MoveList: View {
  let explorer: BoardExplorer
  @Environment(\.dynamicTypeSize) private var typeSize
  let focus: AccessibilityFocusState<DetailDestination?>.Binding

  var body: some View {
    if explorer.match.history.isEmpty {
      Text(Words.noTurns)
    } else {
      if let selected = explorer.selectedMove {
        Text(Words.lastMove).font(.headline).accessibilityAddTraits(.isHeader)
        summary(selected)
      }
      if !explorer.replies.isEmpty {
        Text(Words.recentTurns).font(.headline).accessibilityAddTraits(.isHeader)
        ForEach(explorer.replies) { ply in
          summary(ply)
        }
      }
      if !explorer.otherMoves.isEmpty {
        Text(
          explorer.replies.isEmpty && explorer.selectedMove == nil ? Words.turns : Words.otherMoves
        )
        .font(.headline).accessibilityAddTraits(.isHeader)
        LazyVStack(spacing: 12) {
          ForEach(explorer.otherMoves) { ply in
            summary(ply)
          }
        }
      }
    }
  }

  private func summary(_ ply: Ply) -> some View {
    Button {
      if let first = ply.move.cells.first { explorer.inspect(first) }
    } label: {
      HStack(spacing: 12) {
        PieceTile(orientation: ply.move.orientation, player: ply.player, unit: 11)
          .frame(width: 56, height: 56)
        VStack(alignment: .leading, spacing: 5) {
          let header =
            typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 12))
          header {
            Text(Words.moveNumber(ply.id + 1)).bold().monospacedDigit()
            SeatName(player: ply.player, table: explorer.match.table)
              .accessibilityHidden(true)
          }
          Text(Words.label(ply.move.piece)).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right")
          .font(.footnote.bold()).foregroundStyle(Palette.muted)
          .accessibilityHidden(true)
      }
      .padding(12)
      .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18))
    }
    .buttonStyle(.plain)
    .overlay {
      if ply == explorer.selectedMove {
        RoundedRectangle(cornerRadius: 18).strokeBorder(ply.player.pigment, lineWidth: 2)
      }
    }
    .accessibilityAddTraits(ply == explorer.selectedMove ? .isSelected : [])
    .accessibilityIdentifier("details.move.\(ply.id + 1)")
    .accessibilityFocused(focus, equals: .move(ply.id))
    .accessibilityLabel(ply.spoken)
    .accessibilityHint(Words.explore)
  }
}
