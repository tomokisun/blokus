import KadoMatchmaking
import KadoRules
import SwiftUI

struct PlayersHeader: View {
  let match: Match
  let showMenu: () -> Void
  @ScaledMetric(relativeTo: .title3) private var numberSize: CGFloat = 20
  @ScaledMetric(relativeTo: .caption2) private var pieceSize: CGFloat = 11
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 3) {
      ForEach(Player.allCases, id: \.self) { player in
        seat(player)
      }
      GlassControl(title: Words.menu, symbol: "ellipsis", action: showMenu)
        .accessibilityIdentifier("game.menu")
        .disabled(match.isOver)
    }
  }

  private func seat(_ player: Player) -> some View {
    let current = match.position.turn == player && !match.isOver
    let state = match.position[player]
    let inventory = state.inventory
    let status =
      current ? (player == .blue ? Words.yourTurn : Words.thinking) : state.isOut ? Words.out : nil
    return VStack(spacing: 2) {
      SeatName(player: player, table: match.table, compact: true)
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(inventory.squaresLeft, format: .number)
          .font(.system(size: min(numberSize, 24), weight: .bold, design: .rounded))
          .contentTransition(.numericText(countsDown: true))
        HStack(spacing: 2) {
          Image(systemName: state.isOut ? "nosign" : "square.stack.3d.up.fill")
            .font(.system(size: 10, weight: .bold))
          Text(inventory.piecesLeft, format: .number)
            .font(.system(size: min(pieceSize, 14), weight: .bold, design: .rounded))
            .contentTransition(.numericText(countsDown: true))
        }
        .foregroundStyle(Palette.muted)
      }
      .monospacedDigit().compactLine()
      Capsule().fill(current ? player.pigment : .clear).frame(width: 26, height: 3)
    }
    .padding(.horizontal, 2)
    .padding(.top, 4)
    .padding(.bottom, 3)
    .frame(maxWidth: .infinity)
    .background(player.pigment.opacity(current ? 0.105 : 0), in: RoundedRectangle(cornerRadius: 14))
    .foregroundStyle(state.isOut ? Palette.muted : Palette.ink)
    .accessibilityShowsLargeContentViewer {
      Label {
        VStack {
          Text(match.table.name(for: player))
          Text(Words.squaresLeft(inventory.squaresLeft))
          Text(Words.piecesLeft(inventory.piecesLeft))
        }
      } icon: {
        ColorMark(player: player, size: 34)
      }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: inventory.squaresLeft)
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.20), value: current)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(match.table.name(for: player))
    .accessibilityValue(
      [status, Words.squaresLeft(inventory.squaresLeft), Words.piecesLeft(inventory.piecesLeft)]
        .compactMap { $0 }.joined(separator: ", ")
    )
    .accessibilityIdentifier("seat.\(player.rawValue)")
    .accessibilityAddTraits(current ? .isSelected : [])
  }
}
