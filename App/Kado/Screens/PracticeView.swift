import KadoAI
import KadoMatchmaking
import KadoRules
import SwiftUI

struct PracticeView: View {
  let setup: PracticeSetup
  let model: GameModel
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.reduceGameMotion) private var reduced
  @Environment(\.dismiss) private var dismiss
  @State private var buttonFrame = CGRect.zero

  private var expanded: Bool { textSize.isAccessibilitySize }

  var body: some View {
    VStack(spacing: Spacing.regular) {
      ZStack {
        Text(Words.practice)
          .font(.title3.bold())
          .fixedSize(horizontal: false, vertical: true)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 46)
          .accessibilityAddTraits(.isHeader)
        HStack {
          GlassControl(title: Words.cancel, symbol: "xmark") {
            model.haptics.play(.panel)
            dismiss()
          }
          .accessibilityIdentifier("practice.cancel")
          Spacer()
        }
      }
      ScrollView {
        VStack(spacing: Spacing.regular) {
          scopePicker
          seats
          choices
        }
        .padding(.horizontal, 2)
      }
      .scrollBounceBehavior(.basedOnSize)
      PrimaryButton(title: Words.play) { model.startPractice(setup, from: buttonFrame) }
        .onGeometryChange(for: CGRect.self) {
          $0.frame(in: .global)
        } action: {
          buttonFrame = $0
        }
        .accessibilityIdentifier("practice.play")
    }
    .foregroundStyle(Palette.ink)
    .fontDesign(.rounded)
    .padding(.horizontal, 20)
    .padding(.top, 22)
    .padding(.bottom, Spacing.regular)
    .background(Palette.paper.ignoresSafeArea())
    .presentationDetents(textSize > .xLarge ? [.large] : [.height(555)])
    .panelSurface()
  }

  private var scopePicker: some View {
    Picker(
      Words.opponentLevels,
      selection: Binding(
        get: { setup.scope },
        set: { scope in
          model.haptics.play(.setting)
          withAnimation(Motion.touch.animation(reduced: reduced)) { setup.setScope(scope) }
        })
    ) {
      Text(Words.sameLevel).tag(PracticeSetup.Scope.shared)
      Text(Words.bySeat).tag(PracticeSetup.Scope.individual)
    }
    .pickerStyle(.segmented)
    .accessibilityIdentifier("practice.scope")
  }

  private var seats: some View {
    let table = setup.table
    let columns = Array(
      repeating: GridItem(.flexible(), spacing: Spacing.small), count: expanded ? 2 : 4)
    return LazyVGrid(columns: columns, spacing: Spacing.small) {
      ForEach(Player.allCases, id: \.self) { player in
        if let level = table[player] {
          let selected = setup.scope == .individual && setup.selected == player
          Button {
            model.haptics.play(.setting)
            withAnimation(Motion.touch.animation(reduced: reduced)) { setup.select(player) }
          } label: {
            seat(player, label: Words.level(level.rawValue), selected: selected)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Words.label(player))
          .accessibilityValue(Words.level(level.rawValue))
          .accessibilityAddTraits(selected ? .isSelected : [])
          .accessibilityIdentifier("practice.seat.\(player.rawValue)")
        } else {
          seat(player, label: Words.you, selected: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(table.name(for: player))
            .accessibilityIdentifier("practice.human.\(player.rawValue)")
        }
      }
    }
  }

  private func seat(_ player: Player, label: String, selected: Bool) -> some View {
    VStack(spacing: 6) {
      ColorMark(player: player, size: 18)
      Text(label)
        .font(.subheadline.bold())
        .monospacedDigit()
        .compactLine()
        .foregroundStyle(player == setup.human ? Palette.muted : Palette.ink)
        .contentTransition(reduced ? .opacity : .numericText())
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, minHeight: 68)
    .padding(.vertical, expanded ? 8 : 0)
    .background {
      if player != setup.human {
        RoundedRectangle(cornerRadius: 16)
          .fill(player.pigment.opacity(selected ? 0.15 : 0.07))
          .strokeBorder(player.accent.opacity(selected ? 1 : 0), lineWidth: 2)
      }
    }
    .contentShape(Rectangle())
  }

  private var choices: some View {
    let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: expanded ? 4 : 6)
    let choice = setup.selection
    let tint = setup.scope == .shared ? Palette.tint : setup.selected.badge
    return LazyVGrid(columns: columns, spacing: 7) {
      ForEach(Level.allCases, id: \.self) { level in
        let chosen = level == choice
        Button {
          guard !chosen else { return }
          model.haptics.play(.setting)
          withAnimation(Motion.touch.animation(reduced: reduced)) { setup.choose(level) }
        } label: {
          Text(level.rawValue, format: .number)
            .font(.headline.monospacedDigit())
            .compactLine()
            .foregroundStyle(chosen ? .white : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 46)
            .padding(.vertical, expanded ? 8 : 0)
            .background(chosen ? tint : Palette.surface, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Words.level(level.rawValue))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("practice.level.\(level.rawValue)")
      }
    }
  }
}
