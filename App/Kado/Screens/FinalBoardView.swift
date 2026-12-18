import KadoRules
import SwiftUI

struct FinalBoardView: View {
  let match: Match
  let finish: () -> Void
  let haptics: Haptics
  @Namespace private var inspector
  @Environment(\.reduceGameMotion) private var reduced
  @State private var draft: PlacementModel

  init(match: Match, haptics: Haptics, finish: @escaping () -> Void) {
    self.haptics = haptics
    self.match = match
    self.finish = finish
    _draft = State(initialValue: PlacementModel(human: match.human, haptics: haptics))
  }

  @State private var section: DetailDestination?
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    GeometryReader { proxy in
      let side = proxy.size.width - 24
      VStack(spacing: 14) {
        HStack {
          GlassControl(title: Words.results, symbol: "chevron.left") {
            haptics.play(.panel)
            finish()
          }
          .accessibilityIdentifier("board.results")
          Spacer()
          Text(Words.board).font(.headline.bold()).accessibilityAddTraits(.isHeader)
          Spacer()
          GlassControl(title: Words.turns, symbol: "list.number") { show(.moves) }
            .matchedTransitionSource(id: DetailDestination.moves, in: inspector)
            .accessibilityIdentifier("board.moves")
        }
        Spacer(minLength: 0)
        PlayBoard(
          match: match, draft: draft, side: side, enabled: true, hints: false,
          animatedFrom: match.history.count, speed: .normal, explore: { show(.squares) })
        if let last = match.history.last {
          let facing = last.move.orientation
          let unit = min(28, 60 / CGFloat(max(facing.width, facing.height)))
          Button {
            show(.move(last.id))
          } label: {
            HStack(spacing: 12) {
              PieceTile(orientation: facing, player: last.player, unit: unit)
                .frame(width: 60, height: 60)
              VStack(alignment: .leading, spacing: 4) {
                Text(Words.lastMove).font(.subheadline.bold())
                if !size.isAccessibilitySize {
                  SeatName(player: last.player, table: match.table)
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
          .matchedTransitionSource(id: DetailDestination.move(last.id), in: inspector)
          .accessibilityIdentifier("board.last")
        }
        Spacer(minLength: 0)
      }
      .frame(width: side)
      .padding(.horizontal, 12)
    }
    .sheet(item: $section) { destination in
      BoardDetails(match: match, draft: draft, destination: destination)
        .expanding(from: destination, in: inspector, reduced: reduced || destination == .squares)
    }
  }

  private func show(_ destination: DetailDestination) {
    haptics.play(.panel)
    section = destination
  }
}
