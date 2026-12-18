import KadoMatchmaking
import KadoRules
import SwiftUI

struct BoardDetails: View {
  let draft: PlacementModel
  @State private var explorer: BoardExplorer
  @Environment(\.dynamicTypeSize) private var size
  private var match: Match { explorer.match }

  init(match: Match, draft: PlacementModel, section: DetailSection) {
    self.draft = draft
    _explorer = State(
      initialValue: BoardExplorer(match: match, preview: draft.preview, section: section))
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
              ForEach(Player.allCases, id: \.self) { player in
                details(SeatStatus(player, in: match))
              }
              Text(Words.headerLegend)
              Label(Words.rivalHelp, systemImage: "star.fill")
            case .moves:
              MoveList(explorer: explorer)
            case .squares:
              CellInspector(explorer: explorer, draft: draft)
            }
          }
          .font(.subheadline)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(Spacing.regular)
        }
        .id(explorer.section)
      }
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
    .fontDesign(.rounded)
    .tint(Palette.primaryText)
    .presentationBackground(Palette.paper)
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
      if let action = status.action { Text(action).bold().foregroundStyle(Palette.primaryText) }
      Text(Words.squaresLeft(status.inventory.squaresLeft))
      Text(Words.piecesLeft(status.inventory.piecesLeft))
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(14)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18))
    .accessibilityElement(children: .combine)
  }
}
