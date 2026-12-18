import KadoMatchmaking
import KadoRules
import SwiftUI

struct GlassControl: View {
  let title: String
  let symbol: String
  @Environment(\.isEnabled) private var enabled
  var prominent = false
  let action: () -> Void

  var body: some View {
    if prominent {
      button.buttonStyle(.glassProminent).tint(Palette.tint)
    } else {
      button.buttonStyle(.glass).tint(Palette.ink)
    }
  }

  private var button: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 17, weight: .semibold, design: .rounded))
        .frame(minWidth: 22, minHeight: 22)
        .foregroundStyle(prominent ? Color.white : Palette.ink)
        .opacity(enabled ? 1 : 0.38)
    }
    .buttonBorderShape(.circle)
    .controlSize(.regular)
    .frame(width: 44, height: 44)
    .accessibilityLabel(title)
  }
}

struct PrimaryButton: View {
  let title: String
  var symbol: String = "play.fill"
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: symbol).imageScale(.small)
        Text(title).compactLine()
      }
      .font(.title3.bold())
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, minHeight: 36)
    }
    .controlSize(.large)
    .buttonStyle(.glassProminent)
    .buttonBorderShape(.capsule)
    .tint(Palette.tint)
    .accessibilityLabel(title)
  }
}

struct SeatName: View {
  let player: Player
  let table: ComputerTable
  var compact = false
  @ScaledMetric(relativeTo: .caption) private var compactSize: CGFloat = 12

  var body: some View {
    HStack(spacing: compact ? 4 : 7) {
      ColorMark(player: player, size: compact ? 10 : 15)
      Text(table[player].map { Words.level($0.rawValue) } ?? Words.you)
        .font(
          compact
            ? .system(size: min(compactSize, 15), weight: .bold, design: .rounded)
            : .subheadline.bold()
        )
        .compactLine()
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 1)
        .layoutPriority(1)
      if player == ComputerTable.rivalSeat {
        Image(systemName: "star.fill")
          .font(.system(size: compact ? 9 : 11, weight: .bold))
          .foregroundStyle(Palette.medal)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel(table.name(for: player))
  }
}

extension ComputerTable {
  func name(for player: Player) -> String {
    [
      Words.label(player), self[player].map { Words.level($0.rawValue) } ?? Words.you,
      player == Self.rivalSeat ? Words.rival : nil,
    ]
    .compactMap { $0 }.joined(separator: ", ")
  }
}

struct TableLine: View {
  let table: ComputerTable

  var body: some View {
    HStack(spacing: 0) {
      ForEach([Player.yellow, .red, .green], id: \.self) { player in
        SeatName(player: player, table: table)
          .frame(maxWidth: .infinity, minHeight: 44)
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isStaticText)
      }
    }
  }
}
