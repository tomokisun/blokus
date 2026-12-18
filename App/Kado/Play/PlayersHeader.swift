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
  @ScaledMetric(relativeTo: .caption) private var unitSize: CGFloat = 11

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
      VStack(spacing: compact ? 3 : 4) {
        HStack(spacing: 3) {
          ColorMark(player: player, size: compact ? 12 : 15)
          if let level = match.table[player] {
            Text(Words.levelUnit)
              .font(.system(size: min(unitSize, compact ? 14 : 16), weight: .semibold))
              .fixedSize()
            Text(level.rawValue, format: .number)
          } else {
            Text(Words.you)
              .minimumScaleFactor(0.30)
          }
        }
        .frame(maxHeight: .infinity)
        .padding(.horizontal, 3)
        ProgressTrack(status: status)
          .frame(height: compact ? 5 : 6)
          .padding(.horizontal, 4)
        remaining(status)
          .frame(maxHeight: .infinity)
      }
      .font(compact ? .footnote.bold() : .subheadline.bold())
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.42)
      .padding(.vertical, compact ? 4 : 6)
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
    }
    .buttonStyle(.plain)
    .accessibilityLabel(match.table.name(for: player))
    .accessibilityValue(status.value)
    .accessibilityHint(Words.showDetails)
    .accessibilityIdentifier("seat.\(player.rawValue)")
    .accessibilityAddTraits(status.active ? .isSelected : [])
  }

  private func remaining(_ status: SeatStatus) -> some View {
    let symbol =
      switch status.activity {
      case .blocked: "lock.fill"
      case .complete: "checkmark.seal.fill"
      case .thinking: "hourglass"
      default: "square.stack.3d.up.fill"
      }
    return HStack(spacing: 4) {
      Image(systemName: symbol)
        .font(.system(size: compact ? 11 : 13, weight: .bold))
        .foregroundStyle(Palette.muted)
      Text(status.inventory.piecesLeft, format: .number)
        .contentTransition(.numericText(countsDown: true))
        .animation(
          (speed == .fast ? Motion.touch : .lift).animation(reduced: reduceMotion),
          value: status.inventory.piecesLeft)
      if status.player == match.table.rivalSeat {
        Image(systemName: "star.fill")
          .font(.system(size: compact ? 11 : 13, weight: .bold))
          .foregroundStyle(Palette.medal)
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
            .animation(reduced ? nil : Motion.settle.animation, value: status.placed)
        }
        .clipShape(.rect(cornerRadius: 1.5))
    }
    .accessibilityHidden(true)
  }
}
