import KadoMatchmaking
import KadoRules
import SwiftUI

struct ResultView: View {
  let model: GameModel
  let match: Match
  let finish: Finish
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var counted = false

  private var rating: RatingDisplay {
    RatingDisplay(model.profile, previousRating: finish.previousRating)
  }

  var body: some View {
    GeometryReader { geometry in
      let compact = geometry.size.height < 700
      VStack {
        Spacer(minLength: geometry.size.height * (typeSize.isAccessibilitySize ? 0.04 : 0.12))
        if !match.history.isEmpty && !typeSize.isAccessibilitySize {
          review
        }
        VStack(spacing: 0) {
          if typeSize.isAccessibilitySize {
            ScrollView { summary(compact: compact) }
              .scrollBounceBehavior(.basedOnSize)
            Divider()
          } else {
            ViewThatFits(in: .vertical) {
              summary(compact: compact).fixedSize(horizontal: false, vertical: true)
              ScrollView { summary(compact: compact) }
            }
          }
          HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
              GlassControl(title: Words.home, symbol: "house") { model.home() }
                .accessibilityIdentifier("result.home")
            }
            again
          }
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 18)
          .padding(.top, typeSize.isAccessibilitySize ? 12 : 0)
          .padding(.bottom, compact ? 16 : 22)
        }
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 32))
        .clipShape(RoundedRectangle(cornerRadius: 32))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 4)
        .padding(.horizontal, 10)
        .padding(.bottom, compact ? 10 : 0)
      }
    }
    .background { Color.black.opacity(0.16).ignoresSafeArea() }
    .onAppear {
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.7).delay(0.12)) { counted = true }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("result")
  }

  private var again: some View {
    PrimaryButton(title: Words.again, symbol: "arrow.clockwise") { model.play() }
      .accessibilityIdentifier("result.again")
  }

  private var review: some View {
    Button(action: model.inspectFinalBoard) {
      Label(Words.reviewBoard, systemImage: "square.grid.3x3")
        .font(.subheadline.bold())
        .foregroundStyle(Palette.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 32)
    }
    .buttonStyle(.glass)
    .background(Palette.surface.opacity(0.92), in: Capsule())
    .accessibilityIdentifier("result.board")
  }

  private var ratingView: some View {
    VStack(alignment: typeSize.isAccessibilitySize ? .center : .trailing, spacing: 1) {
      Text(rating.caption).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
      HStack(spacing: 6) {
        if let score = rating.score, let previous = rating.previous, let delta = rating.change {
          Text(counted ? score : previous, format: .number)
            .font(.title3.bold())
            .contentTransition(.numericText(countsDown: delta < 0))
          Text(RatingDisplay.formattedChange(counted ? delta : 0))
            .font(.subheadline.bold())
            .foregroundStyle(Palette.delta(delta))
            .contentTransition(.numericText(countsDown: delta < 0))
        } else {
          Text(rating.value).font(.headline.bold())
        }
      }
      .monospacedDigit()
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(rating.caption)
    .accessibilityValue(rating.measuring ? rating.value : rating.spokenValue)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityIdentifier("result.rating")
  }

  private func summary(compact: Bool) -> some View {
    VStack(spacing: typeSize.isAccessibilitySize ? 7 : (compact ? 12 : 18)) {
      let layout =
        typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
      layout {
        HStack(spacing: 8) {
          if match.rank(of: match.human) == .first && !typeSize.isAccessibilitySize {
            Image(systemName: "trophy.fill").foregroundStyle(Palette.medal).accessibilityHidden(
              true)
          }
          Text(match.resultHeading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("result.placement")
        }
        .font(typeSize.isAccessibilitySize ? .title3.bold() : .title2.bold())
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
        ratingView
      }
      if let reason = match.humanExit, !finish.resigned {
        Text(reason).font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("result.exit")
      }
      if let scores = match.position.finalScores {
        VStack(spacing: 3) {
          ForEach(match.standings, id: \.self) { player in
            ScoreRow(
              match: match, player: player, rank: scores.place(of: player),
              score: scores[player], compact: compact
            )
            .accessibilityIdentifier("score.\(player.rawValue)")
          }
        }
      } else if finish.excludedFromMeasurement == true {
        Text(Words.notMeasured).font(.subheadline).foregroundStyle(Palette.muted)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("result.notMeasured")
      }
      Divider()
      VStack(spacing: compact ? 8 : 12) {
        Text(Words.nextTable).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
        TableLine(table: model.nextTable)
      }
      if typeSize.isAccessibilitySize {
        if !match.history.isEmpty { review }
        Button(Words.home) { model.home() }
          .font(.headline).buttonStyle(.glass)
          .accessibilityIdentifier("result.home")
      }
    }
    .padding(.horizontal, 18)
    .padding(.top, compact ? 16 : 22)
    .padding(.bottom, typeSize.isAccessibilitySize ? 12 : (compact ? 12 : 18))
  }
}

private struct ScoreRow: View {
  let match: Match
  let player: Player
  let rank: Place
  let score: Int
  let compact: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let state = match.position[player]
    let bonus = state.inventory.piecesLeft == 0
    let stacked = typeSize >= .xxLarge
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: Spacing.small) {
        Text(Words.rank(rank)).font(.caption.bold())
          .foregroundStyle(Palette.muted).frame(width: stacked ? nil : 36)
        if !typeSize.isAccessibilitySize { SeatName(player: player, table: match.table) }
        Spacer(minLength: 0)
        if bonus && !stacked {
          bonuses(state.inventory, alignment: .trailing)
        }
        Text(score, format: .number.sign(strategy: .always()))
          .font(.headline.monospacedDigit().bold())
          .frame(minWidth: 38, alignment: .trailing)
          .accessibilityLabel(Words.points(score))
      }
      .fixedSize(horizontal: false, vertical: true)
      if typeSize.isAccessibilitySize {
        SeatName(player: player, table: match.table)
          .frame(maxWidth: .infinity)
      }
      if bonus && stacked {
        bonuses(state.inventory, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, typeSize.isAccessibilitySize ? 12 : (stacked ? 4 : 0))
    .frame(minHeight: compact ? 36 : 42)
    .background(
      match.human.pigment.opacity(player == match.human ? 0.10 : 0),
      in: RoundedRectangle(cornerRadius: 12)
    )
    .accessibilityElement(children: .combine)
  }

  private func bonuses(_ inventory: Inventory, alignment: HorizontalAlignment) -> some View {
    VStack(alignment: alignment, spacing: 0) {
      Text(Words.allBonus)
      if inventory.lastPiece == .monomino { Text(Words.lastBonus) }
    }
    .font(.caption2.weight(.medium)).foregroundStyle(Palette.muted)
  }
}
