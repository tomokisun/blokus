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
  @Environment(\.dynamicTypeSize) private var size
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        if !size.isAccessibilitySize {
          Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
        }
        Text(title)
          .lineLimit(nil)
          .fixedSize(horizontal: false, vertical: true)
          .multilineTextAlignment(.center)
      }
      .font(size.isAccessibilitySize ? .headline.bold() : .title3.bold())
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
  enum Style { case regular, header, smallHeader }
  var style: Style = .regular
  @Environment(\.dynamicTypeSize) private var size
  @ScaledMetric(relativeTo: .caption) private var compactSize: CGFloat = 12

  var body: some View {
    let compact = style != .regular
    let headerSize = style == .header ? min(compactSize + 2, 17) : min(compactSize, 15)
    let stacked = !compact && size >= .xxLarge
    let layout =
      stacked
      ? AnyLayout(VStackLayout(spacing: 3))
      : AnyLayout(HStackLayout(spacing: compact ? 4 : 7))
    layout {
      HStack(spacing: compact ? 4 : 7) {
        ColorMark(player: player, size: compact ? headerSize - 2 : (stacked ? 24 : 15))
        Text(table[player].map { Words.level($0.rawValue) } ?? Words.you)
          .font(
            compact
              ? .system(size: headerSize, weight: .bold, design: .rounded)
              : .subheadline.bold()
          )
          .lineLimit(stacked ? nil : 1).minimumScaleFactor(stacked ? 1 : 0.70)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 1)
          .layoutPriority(1)
      }
      if player == ComputerTable.rivalSeat {
        if stacked {
          Label(Words.rival, systemImage: "star.fill")
            .font(.footnote.bold()).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          Image(systemName: "star.fill")
            .font(.system(size: compact ? min(11, headerSize - 3) : 11, weight: .bold))
            .foregroundStyle(Palette.medal)
        }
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
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let stacked = size >= .xxLarge
    let layout =
      stacked ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 0))
    layout {
      ForEach([Player.yellow, .red, .green], id: \.self) { player in
        SeatName(player: player, table: table)
          .frame(maxWidth: .infinity, minHeight: 44)
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isStaticText)
      }
    }
  }
}
