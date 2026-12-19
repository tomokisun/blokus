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
    .id(size)
  }
}

struct SeatName: View {
  let player: Player
  let table: ComputerTable
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let stacked = size.isAccessibilitySize
    let layout =
      stacked
      ? AnyLayout(VStackLayout(spacing: 3))
      : AnyLayout(HStackLayout(spacing: 7))
    layout {
      HStack(spacing: 7) {
        ColorMark(player: player, size: stacked ? 24 : 15)
        Text(table[player].map { Words.level($0.rawValue) } ?? Words.you)
          .font(.subheadline.bold())
          .lineLimit(stacked ? nil : 1).minimumScaleFactor(stacked ? 1 : 0.70)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 1)
          .layoutPriority(1)
      }
      if player == table.rivalSeat {
        if stacked {
          Label(Words.rival, systemImage: "star.fill")
            .font(.footnote.bold()).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          Image(systemName: "star.fill")
            .font(.system(size: 11, weight: .bold))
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
      player == rivalSeat ? Words.rival : nil,
    ]
    .compactMap { $0 }.joined(separator: Words.listSeparator)
  }
}

struct TableLine: View {
  let table: ComputerTable
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    HStack(spacing: size.isAccessibilitySize ? 14 : 0) {
      ForEach(table.computers, id: \.self) { player in
        Group {
          if size.isAccessibilitySize, let level = table[player] {
            VStack(spacing: 4) {
              HStack(spacing: 6) {
                ColorMark(player: player, size: 24)
                if player == table.rivalSeat {
                  Image(systemName: "star.fill")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Palette.medal)
                }
              }
              Text(Words.level(level.rawValue)).font(.subheadline.bold()).compactLine()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(table.name(for: player))
          } else {
            SeatName(player: player, table: table)
          }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("table.opponent.\(player.rawValue)")
      }
    }
  }
}
