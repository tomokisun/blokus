import KadoRules
import SwiftUI

struct FinalBoardView: View {
  let match: Match
  let finish: () -> Void
  @State private var draft: PlacementModel

  init(match: Match, finish: @escaping () -> Void) {
    self.match = match
    self.finish = finish
    _draft = State(initialValue: PlacementModel(human: match.human))
  }

  @State private var section: DetailDestination?
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    GeometryReader { proxy in
      let side = proxy.size.width - 24
      VStack(spacing: 14) {
        HStack {
          GlassControl(title: Words.results, symbol: "chevron.left", action: finish)
            .accessibilityIdentifier("board.results")
          Spacer()
          Text(Words.board).font(.headline.bold()).accessibilityAddTraits(.isHeader)
          Spacer()
          GlassControl(title: Words.turns, symbol: "list.number") { section = .moves }
            .accessibilityIdentifier("board.moves")
        }
        Spacer(minLength: 0)
        PlayBoard(
          match: match, draft: draft, side: side, enabled: true, hints: false,
          animatedFrom: match.history.count, speed: .normal, explore: { section = .squares })
        if let last = match.history.last {
          let facing = last.move.orientation
          let unit = min(28, 60 / CGFloat(max(facing.width, facing.height)))
          Button {
            section = .move(last.id)
          } label: {
            HStack(spacing: 12) {
              PieceTile(orientation: facing, player: last.player, unit: unit)
                .frame(width: 60, height: 60)
              VStack(alignment: .leading, spacing: 4) {
                Text(Words.lastMove).font(.subheadline.bold())
                if !size.isAccessibilitySize {
                  Text(match.table.name(for: last.player)).font(.subheadline)
                    .foregroundStyle(Palette.muted)
                }
              }
              Spacer()
              Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
            }
            .padding(12)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Words.lastMove)
          .accessibilityValue(last.spoken)
          .accessibilityIdentifier("board.last")
        }
        Spacer(minLength: 0)
      }
      .frame(width: side)
      .padding(.horizontal, 12)
    }
    .sheet(item: $section) { BoardDetails(match: match, draft: draft, destination: $0) }
  }
}
