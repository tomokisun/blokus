import KadoMatchmaking
import KadoRules
import SwiftUI

struct HomeView: View {
  let model: GameModel
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    GeometryReader { proxy in
      ViewThatFits(in: .vertical) {
        page(size: proxy.size)
        ScrollView { page(size: proxy.size) }
      }
    }
  }

  private func page(size: CGSize) -> some View {
    let large = typeSize.isAccessibilitySize
    let compact = size.height < 700 || large
    let brand =
      large
      ? AnyLayout(HStackLayout(spacing: Spacing.regular))
      : AnyLayout(VStackLayout(spacing: compact ? 14 : 21))
    let iconSize = min(
      size.width * 0.44, size.height * (large ? 0.10 : 0.225))
    return VStack(spacing: 0) {
      HStack {
        GlassControl(title: Words.instructions, symbol: "questionmark") {
          model.panel = .instructions
        }
        .accessibilityIdentifier("home.help")
        Spacer()
        GlassControl(title: Words.settings, symbol: "gearshape") { model.panel = .settings }
          .accessibilityIdentifier("home.settings")
      }
      .padding(.top, Spacing.small)
      Spacer(minLength: Spacing.medium)
      brand {
        Emblem(side: iconSize)
        Text(Words.name)
          .font(
            large
              ? .largeTitle.weight(.heavy)
              : .system(size: compact ? 58 : 72, weight: .heavy, design: .rounded)
          )
          .compactLine()
          .tracking(-3)
          .foregroundStyle(Palette.ink)
          .accessibilityAddTraits(.isHeader)
      }
      Spacer(minLength: large ? 12 : (compact ? 26 : 40))
      RecordLine(profile: model.profile)
        .padding(.horizontal, Spacing.small)
      Spacer(minLength: large ? 12 : (compact ? 26 : 40))
      VStack(spacing: Spacing.regular) {
        Text(model.match == nil ? Words.nextTable : Words.thisTable)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(Palette.muted)
        TableLine(table: model.homeTable)
      }
      .padding(.bottom, compact ? Spacing.large : Spacing.roomy)
      PrimaryButton(title: model.match == nil ? Words.play : Words.resume) { model.play() }
        .accessibilityIdentifier(model.match == nil ? "home.play" : "home.resume")
        .padding(.bottom, compact ? 18 : 12)
    }
    .padding(.horizontal, Spacing.large)
    .frame(maxWidth: .infinity, minHeight: size.height)
  }
}

private struct RecordLine: View {
  let profile: PlayerProfile
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 14))
    let rating = RatingDisplay(profile)
    layout {
      VStack(spacing: Spacing.hair) {
        Text(rating.value)
          .font(.title.bold()).monospacedDigit()
          .foregroundStyle(Palette.primaryText)
          .contentTransition(.numericText())
        Text(rating.caption).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
      }
      .compactLine()
      .frame(minWidth: 75)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Words.rating)
      .accessibilityValue(rating.measuring ? rating.spokenValue : rating.value)
      .accessibilityAddTraits(.isStaticText)
      .accessibilityIdentifier("home.rating")
      if !size.isAccessibilitySize {
        Rectangle().fill(Palette.line).frame(width: 1, height: 38)
      }
      HStack(spacing: 0) {
        count(.first, profile.placements.first)
        count(.second, profile.placements.second)
        count(.third, profile.placements.third)
        count(.fourth, profile.placements.fourth)
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Words.games(profile.gamesPlayed))
    }
  }

  private func count(_ place: Place, _ value: Int) -> some View {
    VStack(spacing: Spacing.hair) {
      Text(value, format: .number)
        .font(.title2.bold()).monospacedDigit()
        .contentTransition(.numericText())
      Text(Words.rank(place)).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
    }
    .compactLine()
    .frame(maxWidth: .infinity, minHeight: 48)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel(Words.rank(place))
    .accessibilityValue(Words.times(value))
  }
}
