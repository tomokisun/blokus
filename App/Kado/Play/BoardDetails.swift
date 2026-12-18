import KadoMatchmaking
import KadoRules
import SwiftUI

struct BoardDetails: View {
  let draft: PlacementModel
  let destination: DetailDestination
  @AccessibilityFocusState private var focus: DetailDestination?
  @State private var explorer: BoardExplorer
  @Environment(\.dynamicTypeSize) private var size
  private var match: Match { explorer.match }

  init(match: Match, draft: PlacementModel, destination: DetailDestination) {
    self.destination = destination
    self.draft = draft
    _explorer = State(
      initialValue: BoardExplorer(
        match: match, preview: draft.preview, section: destination.section,
        selectedMoveID: destination.selectedMoveID))
  }
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        if size.isAccessibilitySize {
          tabs.pickerStyle(.menu)
        } else {
          tabs.pickerStyle(.segmented)
        }
        ScrollView {
          VStack(alignment: .leading, spacing: Spacing.regular) {
            switch explorer.section {
            case .players:
              ForEach(destination.players, id: \.self) { player in
                details(SeatStatus(player, in: match))
              }
              Text(Words.headerLegend)
              Label(match.table.rivalLegend, systemImage: "star.fill")
                .accessibilityIdentifier("details.rival")
            case .moves:
              MoveList(explorer: explorer, focus: $focus)
            case .squares:
              CellInspector(explorer: explorer, draft: draft)
            }
          }
          .font(.subheadline)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(Spacing.regular)
        }
        .id(explorer.section)
        .transition(.opacity)
        .task(id: explorer.section) {
          await Task.yield()
          guard !Task.isCancelled, explorer.section == destination.section else { return }
          focus = destination
        }
      }
      .animation(Motion.dissolve.animation, value: explorer.section)
      .background(Palette.paper)
      .navigationTitle(Words.details)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(Words.done, systemImage: "checkmark") { dismiss() }
            .tint(Palette.tint)
            .accessibilityIdentifier("details.done")
        }
      }
    }
    .accessibilityDefaultFocus($focus, destination)
    .fontDesign(.rounded)
    .tint(Palette.primaryText)
    .panelSurface()
  }

  private var tabs: some View {
    @Bindable var selection = explorer
    return Picker(Words.details, selection: $selection.section) {
      ForEach(DetailSection.allCases) { section in
        Text(section.name).tag(section)
      }
    }
    .padding(.horizontal)
    .padding(.vertical, 6)
    .accessibilityIdentifier("details.sections")
  }

  private func details(_ status: SeatStatus) -> some View {
    VStack(alignment: .leading, spacing: Spacing.small) {
      HStack {
        ColorMark(player: status.player, size: 18)
        Text(match.table.name(for: status.player)).font(.headline.bold())
      }
      ProgressTrack(status: status).frame(height: 6)
      if let action = status.action { Text(action).bold().foregroundStyle(status.player.accent) }
      Text(Words.squaresLeft(status.inventory.squaresLeft))
      Text(Words.piecesLeft(status.inventory.piecesLeft))
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(14)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18))
    .overlay {
      if destination.selectedPlayer == status.player {
        RoundedRectangle(cornerRadius: 18).strokeBorder(status.player.pigment, lineWidth: 2)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(match.table.name(for: status.player))
    .accessibilityValue(status.value)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityAddTraits(destination.selectedPlayer == status.player ? .isSelected : [])
    .accessibilityIdentifier("details.seat.\(status.player.rawValue)")
    .accessibilityFocused($focus, equals: .player(status.player))
  }
}
