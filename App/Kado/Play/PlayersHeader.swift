import KadoMatchmaking
import KadoRules
import SwiftUI

struct PlayersHeader: View {
  let match: Match
  let speed: ComputerSpeed
  let compact: Bool
  let details: (Player) -> Void
  let showMenu: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 3) {
      ForEach(Player.allCases, id: \.self) { player in
        seat(SeatStatus(player, in: match))
      }
      GlassControl(title: Words.menu, symbol: "ellipsis", action: showMenu)
        .accessibilityIdentifier("game.menu")
        .disabled(match.isOver)
    }
  }

  private func seat(_ status: SeatStatus) -> some View {
    let player = status.player
    return Button(action: { details(player) }) {
      VStack(spacing: compact ? 4 : 6) {
        SeatName(player: player, table: match.table, style: compact ? .smallHeader : .header)
        ProgressTrack(status: status)
          .frame(height: compact ? 5 : 6)
          .padding(.horizontal, 4)
        remaining(status)
          .font(compact ? .caption.bold() : .footnote.bold()).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.75)
      }
      .padding(.horizontal, 2)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        player.pigment.opacity(status.active ? 0.12 : 0),
        in: RoundedRectangle(cornerRadius: 15)
      )
      .overlay {
        if status.active {
          RoundedRectangle(cornerRadius: 15).strokeBorder(player.pigment, lineWidth: 1.5)
        }
      }
      .contentShape(Rectangle())
      .foregroundStyle(status.activity == .blocked ? Palette.muted : Palette.ink)
      .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(match.table.name(for: player))
    .accessibilityValue(status.value)
    .accessibilityHint(Words.showDetails)
    .accessibilityIdentifier("seat.\(player.rawValue)")
    .accessibilityAddTraits(status.active ? .isSelected : [])
  }

  private func remaining(_ status: SeatStatus) -> some View {
    HStack(spacing: 3) {
      switch status.activity {
      case .blocked:
        Image(systemName: "minus.circle.fill")
        Text(Words.outShort)
      case .complete:
        Image(systemName: "checkmark.seal.fill")
        Text(Words.allShort)
      default:
        Image(systemName: status.activity == .thinking ? "ellipsis" : "square.stack.3d.up.fill")
          .font(compact ? .caption2.weight(.bold) : .caption.bold()).foregroundStyle(Palette.muted)
        Text(Words.remaining(status.inventory.piecesLeft))
          .contentTransition(.numericText(countsDown: true))
          .animation(
            reduceMotion ? nil : .easeOut(duration: speed == .fast ? 0.10 : 0.2),
            value: status.inventory.piecesLeft)
      }
    }
  }
}

struct ProgressTrack: View {
  let status: SeatStatus
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.displayScale) private var displayScale
  var body: some View {
    GeometryReader { proxy in
      let width = SeatStatus.filledWidth(
        placed: status.placed, width: proxy.size.width, scale: displayScale)
      Rectangle().fill(Palette.ink.opacity(0.11))
        .overlay(alignment: .leading) {
          Rectangle().fill(status.player.pigment)
            .frame(width: width)
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: status.placed)
        }
        .clipShape(.rect(cornerRadius: 1.5))
    }
    .accessibilityHidden(true)
  }
}
