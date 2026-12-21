import KadoMatchmaking
import KadoRules
import SwiftUI

struct HomeView: View {
  let model: GameModel
  let shortcuts: Namespace.ID
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var buttonFrame = CGRect.zero
  @State private var practiceFrame = CGRect.zero
  private let material = BoardMaterial()

  var body: some View {
    GeometryReader { proxy in
      VStack(spacing: 0) {
        if typeSize.isAccessibilitySize {
          GeometryReader { available in
            ScrollView { page(size: proxy.size).frame(minHeight: available.size.height) }
              .scrollBounceBehavior(.basedOnSize)
          }
        } else {
          ViewThatFits(in: .vertical) {
            page(size: proxy.size)
            ScrollView { page(size: proxy.size) }
          }
        }
        playButton
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, Spacing.large)
          .padding(.top, typeSize.isAccessibilitySize ? 12 : 0)
          .padding(.bottom, proxy.size.height < 700 && !typeSize.isAccessibilitySize ? 18 : 12)
      }
    }
    .task(id: material.finish) {
      if let match = model.match {
        await material.artwork.prepare(match.history, finish: material.finish)
      }
    }
  }

  private var playButton: some View {
    PrimaryButton(title: model.match == nil ? Words.play : Words.resume) {
      model.play(from: buttonFrame)
    }
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .global)
    } action: {
      buttonFrame = $0
    }
    .accessibilityIdentifier(model.match == nil ? "home.play" : "home.resume")
  }

  private var practiceButton: some View {
    let title = model.hasPausedPractice ? Words.resumePractice : Words.practice
    let symbol = "slider.horizontal.3"
    return Group {
      if typeSize.isAccessibilitySize {
        GlassControl(title: title, symbol: symbol) { model.openPractice(from: practiceFrame) }
          .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
      } else {
        Button {
          model.openPractice(from: practiceFrame)
        } label: {
          Label(title, systemImage: symbol)
            .font(.subheadline.bold())
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .frame(minHeight: 26)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .frame(minHeight: 44)
        .accessibilityLabel(title)
      }
    }
    .accessibilityIdentifier("home.practice")
    .matchedTransitionSource(id: "home.practice", in: shortcuts)
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .global)
    } action: {
      practiceFrame = $0
    }
  }

  private var compactBrand: some View {
    HStack(spacing: Spacing.small) {
      Emblem(side: 42, entrance: .home)
      Text(Words.name).font(.title3.weight(.heavy)).compactLine().tracking(-2)
        .accessibilityAddTraits(.isHeader)
    }
  }

  private var header: some View {
    let grouped = typeSize.isAccessibilitySize && model.canPractice
    return HStack(spacing: Spacing.small) {
      if grouped {
        compactBrand
        Spacer(minLength: 0)
      }
      GlassControl(title: Words.instructions, symbol: "questionmark") {
        model.haptics.play(.panel)
        model.panel = .instructions
      }
      .matchedTransitionSource(id: Panel.instructions, in: shortcuts)
      .accessibilityIdentifier("home.help")
      if !grouped { Spacer(minLength: 0) }
      if model.canPractice {
        practiceButton
      } else if typeSize.isAccessibilitySize {
        compactBrand
      }
      if !grouped { Spacer(minLength: 0) }
      GlassControl(title: Words.settings, symbol: "gearshape") {
        model.haptics.play(.panel)
        model.panel = .settings
      }
      .matchedTransitionSource(id: Panel.settings, in: shortcuts)
      .accessibilityIdentifier("home.settings")
    }
    .padding(.top, Spacing.small)
  }

  private func page(size: CGSize) -> some View {
    let large = typeSize.isAccessibilitySize
    let compact = size.height < 700 || large
    let iconSize = min(size.width * 0.44, size.height * (typeSize >= .xxLarge ? 0.18 : 0.225))
    return VStack(spacing: 0) {
      header
      if !large {
        Spacer(minLength: Spacing.medium)
        VStack(spacing: compact ? 14 : 21) {
          Emblem(side: iconSize, entrance: .home)
          Text(Words.name)
            .font(.system(size: compact ? 58 : 72, weight: .heavy, design: .rounded))
            .compactLine()
            .tracking(-3)
            .foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
        }
      }
      Spacer(minLength: large ? 12 : (compact ? 26 : 40))
      RecordLine(profile: model.profile)
        .padding(.horizontal, Spacing.small)
      Spacer(minLength: large ? 12 : (compact ? 26 : 40))
      VStack(spacing: large ? Spacing.small : Spacing.regular) {
        HStack(spacing: 12) {
          Text(model.match == nil ? Words.nextTable : Words.thisTable)
            .font(large ? .caption.weight(.medium) : .subheadline.weight(.medium))
            .compactLine()
          if model.profile.gamesPlayed == 0 && typeSize < .xxLarge {
            Label {
              Text(Words.rival)
            } icon: {
              Image(systemName: "star.fill").foregroundStyle(Palette.medal)
            }
            .font(.footnote.bold())
          }
        }
        .foregroundStyle(Palette.muted)
        .multilineTextAlignment(.center)
        TableLine(table: model.homeTable)
      }
      .padding(.bottom, large ? Spacing.small : compact ? Spacing.large : Spacing.roomy)
    }
    .padding(.horizontal, Spacing.large)
    .frame(maxWidth: .infinity)
  }
}

private struct RecordLine: View {
  let profile: PlayerProfile
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
    let rating = RatingDisplay(profile)
    layout {
      VStack(spacing: Spacing.hair) {
        Text(rating.value)
          .font(.title.bold()).monospacedDigit()
          .foregroundStyle(Palette.primaryText)
          .contentTransition(.numericText())
        HStack(spacing: 4) {
          Text(rating.caption).foregroundStyle(Palette.muted)
          if let change = rating.change {
            Text(RatingDisplay.formattedChange(change))
              .bold().foregroundStyle(Palette.delta(change))
          }
        }
        .font(.caption.weight(.medium))
        .fixedSize(horizontal: false, vertical: true)
      }
      .lineLimit(size.isAccessibilitySize ? nil : 1)
      .minimumScaleFactor(size.isAccessibilitySize ? 1 : 0.75)
      .frame(minWidth: 75)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Words.rating)
      .accessibilityValue(rating.spokenValue)
      .accessibilityAddTraits(.isStaticText)
      .accessibilityIdentifier("home.rating")
      if !size.isAccessibilitySize {
        Rectangle().fill(Palette.line).frame(width: 1, height: 38)
      }
      Group {
        if size.isAccessibilitySize {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 6) {
            counts
          }
        } else {
          HStack(spacing: 4) { counts }
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Words.games(profile.gamesPlayed))
    }
  }

  @ViewBuilder private var counts: some View {
    count(.first, profile.placements.first)
    count(.second, profile.placements.second)
    count(.third, profile.placements.third)
    count(.fourth, profile.placements.fourth)
  }

  private func count(_ place: Place, _ value: Int) -> some View {
    let inline = size.isAccessibilitySize
    let layout =
      inline ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: Spacing.hair))
    let rank = Text(Words.rank(place)).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
    return layout {
      if inline { rank }
      Text(value, format: .number)
        .font(inline ? .headline.bold() : .title2.bold()).monospacedDigit()
        .contentTransition(.numericText())
      if !inline { rank }
    }
    .compactLine()
    .frame(maxWidth: .infinity, minHeight: 48)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel(Words.rank(place))
    .accessibilityValue(Words.times(value))
  }
}
