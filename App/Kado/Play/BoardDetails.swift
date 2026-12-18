import KadoMatchmaking
import KadoRules
import SwiftUI

struct BoardDetails: View {
  let match: Match
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.regular) {
          ForEach(Player.allCases, id: \.self) { player in
            details(SeatStatus(player, in: match))
          }
          Text(Words.headerLegend)
          Label(Words.rivalHelp, systemImage: "star.fill")
        }
        .font(.subheadline)
        .padding(Spacing.regular)
      }
      .background(Palette.paper)
      .navigationTitle(Words.details)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(Words.done, systemImage: "checkmark") { dismiss() }
            .accessibilityIdentifier("details.done")
        }
      }
    }
    .fontDesign(.rounded)
    .tint(Palette.primaryText)
    .presentationBackground(Palette.paper)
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
