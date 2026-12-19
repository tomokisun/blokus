import SwiftUI

struct PanelView: View {
  let panel: Panel
  let model: GameModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Group {
        switch panel {
        case .instructions: InstructionsView(human: model.homeTable.human)
        case .settings: SettingsView(model: model)
        case .privacy: PrivacyView()
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(Words.done, systemImage: "checkmark") { dismiss() }
            .tint(Palette.tint)
            .accessibilityIdentifier("panel.done")
        }
      }
    }
    .fontDesign(.rounded)
    .foregroundStyle(Palette.ink)
    .tint(Palette.primaryText)
    .panelSurface()
  }
}

private struct SettingsView: View {
  @Bindable var model: GameModel
  @State private var confirming = false
  @Namespace private var confirmation
  @Environment(\.reduceGameMotion) private var reduced
  @Environment(\.dynamicTypeSize) private var typeSize

  @ViewBuilder private func setting(_ title: String, symbol: String) -> some View {
    if typeSize.isAccessibilitySize {
      Text(title)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    } else {
      Label(title, systemImage: symbol)
    }
  }

  private var version: String {
    let info = Bundle.main.infoDictionary
    let release = info?["CFBundleShortVersionString"] as? String ?? ""
    let build = info?["CFBundleVersion"] as? String ?? ""
    return "\(release) (\(build))"
  }

  var body: some View {
    Form {
      Section {
        Picker(selection: $model.preferences.speed) {
          Text(Words.normal).tag(ComputerSpeed.normal)
          Text(Words.fast).tag(ComputerSpeed.fast)
        } label: {
          setting(Words.speed, symbol: "speedometer")
        }
        .accessibilityIdentifier("settings.speed")
        Picker(selection: $model.preferences.haptics) {
          Text(Words.fullHaptics).tag(HapticMode.full)
          Text(Words.subtleHaptics).tag(HapticMode.subtle)
          Text(Words.off).tag(HapticMode.off)
        } label: {
          setting(Words.haptics, symbol: "waveform")
        }
        .accessibilityIdentifier("settings.haptics")
        Toggle(isOn: $model.preferences.hints) {
          setting(Words.hints, symbol: "lightbulb")
        }
        .tint(Palette.tint)
        .accessibilityIdentifier("settings.hints")
      } footer: {
        Text(Words.hintsBody)
      }
      .listRowBackground(Palette.surface)
      Section {
        NavigationLink {
          PrivacyView()
        } label: {
          setting(Words.privacy, symbol: "hand.raised")
        }
        .accessibilityIdentifier("settings.privacy")
        LabeledContent {
          Text(version).monospacedDigit()
        } label: {
          setting(Words.version, symbol: "info.circle")
        }
      }
      .listRowBackground(Palette.surface)
      Section {
        Button(role: .destructive) {
          model.haptics.play(.panel)
          confirming = true
        } label: {
          setting(Words.reset, symbol: "arrow.counterclockwise")
            .foregroundStyle(Palette.warning)
        }
        .matchedTransitionSource(id: "reset", in: confirmation)
        .accessibilityIdentifier("settings.reset")
      }
      .listRowBackground(Palette.surface)
    }
    .scrollContentBackground(.hidden)
    .background(Palette.paper)
    .navigationTitle(Words.settings)
    .sheet(isPresented: $confirming) {
      DestructiveConfirmation(
        title: Words.resetTitle, message: Words.resetBody,
        action: Words.reset, confirm: model.resetProgress
      )
      .expanding(from: "reset", in: confirmation, reduced: reduced)
    }
  }
}

private struct PrivacyView: View {
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.large) {
        section(Words.local, Words.localBody)
        section(Words.retention, Words.deletionBody)
        section(Words.offline, Words.offlineBody)
        VStack(alignment: .leading, spacing: 8) {
          Text(Words.contact).font(.title3.bold()).accessibilityAddTraits(.isHeader)
          Text(verbatim: Words.supportAddress)
            .typesettingLanguage(Locale.Language(identifier: "zxx"))
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .accessibilityLabel(Words.contact)
            .accessibilityValue(Text(verbatim: Words.supportAddress))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.large)
    }
    .background(Palette.paper)
    .navigationTitle(Words.privacy)
  }

  private func section(_ title: String, _ body: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
      Text(body).foregroundStyle(Palette.muted).lineSpacing(4)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
