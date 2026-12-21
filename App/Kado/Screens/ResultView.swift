import KadoMatchmaking
import KadoRules
import SwiftUI

struct ResultView: View {
  let model: GameModel
  let match: Match
  let finish: Finish
  @Environment(\.reduceGameMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var revealed = Set<Player>()
  @State private var counted = Set<Player>()
  @State private var rolled = 0
  @State private var reviewReady = false
  @AccessibilityFocusState(for: .voiceOver) private var focusedHeading: Bool
  @State private var accent: HapticCue?

  private var won: Bool { match.rank(of: match.human) == .first }

  private var rating: RatingDisplay? {
    finish.previousRating.map { RatingDisplay(model.profile, previousRating: $0) }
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
        .overlay {
          if let accent {
            FinishAccent(human: match.human, won: won) {
              guard model.page == .result, !model.clearing, model.match?.id == match.id else {
                return
              }
              model.haptics.play(accent)
              focusedHeading = true
            }
          }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, compact ? 10 : 0)
      }
    }
    .background { Color.black.opacity(0.16).ignoresSafeArea() }
    .task { await reveal() }
    .task {
      if !reduceMotion {
        do { try await Task.sleep(for: Motion.travel.duration) } catch { return }
      }
      withAnimation(Motion.dissolve.animation) { reviewReady = true }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("result")
  }

  private func reveal() async {
    let rows = finish.resigned ? [] : match.standings
    guard model.beginReveal(for: match.id) else {
      revealed = Set(rows)
      counted = Set(rows)
      rolled = rating?.change ?? 0
      return
    }
    let schedule = ResultSequence(standings: rows, won: won, change: rating?.change)
    let start = ContinuousClock.now
    #if DEBUG
      MotionTrace.current?.mark("result", .travel, detail: won ? "first" : "other")
    #endif
    for beat in schedule.beats {
      do { try await Task.sleep(until: start + .milliseconds(beat.time), clock: .continuous) } catch
      { return }
      guard model.page == .result, !model.clearing, model.match?.id == match.id else { return }
      if beat.moment != .finish { model.haptics.play(beat.cue) }
      switch beat.moment {
      case .reveal(let player):
        #if DEBUG
          MotionTrace.current?.mark("row", .lift, detail: String(describing: player))
        #endif
        withAnimation(Motion.lift.animation(reduced: reduceMotion)) { _ = revealed.insert(player) }
      case .count(let player):
        withAnimation(Motion.touch.animation(reduced: reduceMotion)) { _ = counted.insert(player) }
      case .rating(let change):
        withAnimation(Motion.touch.animation(reduced: reduceMotion)) { rolled = change }
      case .finish:
        accent = beat.cue
      }
    }
  }

  private var again: some View {
    PrimaryButton(title: Words.again, symbol: "arrow.clockwise") { model.playAgain() }
      .accessibilityIdentifier("result.again")
  }

  private var review: some View {
    Button {
      model.haptics.play(.panel)
      model.inspectFinalBoard()
    } label: {
      Label(Words.reviewBoard, systemImage: "square.grid.3x3")
        .font(.subheadline.bold())
        .foregroundStyle(Palette.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 32)
    }
    .buttonStyle(.glass)
    .background(Palette.surface.opacity(0.92), in: Capsule())
    .opacity(reviewReady ? 1 : 0)
    .allowsHitTesting(reviewReady)
    .accessibilityHidden(!reviewReady)
    .accessibilitySortPriority(-1)
    .accessibilityIdentifier("result.board")
  }

  private var practiceBadge: some View {
    Label(Words.practice, systemImage: "slider.horizontal.3")
      .font(.subheadline.bold())
      .foregroundStyle(Palette.primaryText)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(Palette.primaryText.opacity(0.09), in: Capsule())
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Words.practice)
      .accessibilityAddTraits(.isStaticText)
      .accessibilityIdentifier("result.practice")
  }

  private func ratingView(_ rating: RatingDisplay) -> some View {
    VStack(alignment: typeSize.isAccessibilitySize ? .center : .trailing, spacing: 1) {
      Text(rating.caption).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
      HStack(spacing: 6) {
        if let previous = rating.previous, let delta = rating.change {
          if reduceMotion {
            RatingRoll(previous: previous, change: delta, amount: Double(rolled == 0 ? 0 : delta))
              .id(rolled == 0)
              .transition(.opacity)
          } else {
            RatingRoll(previous: previous, change: delta, amount: Double(rolled))
          }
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
          if won && !typeSize.isAccessibilitySize {
            Image(systemName: "trophy.fill").foregroundStyle(Palette.medal).accessibilityHidden(
              true)
          }
          Text(match.resultHeading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($focusedHeading)
            .accessibilityIdentifier("result.placement")
        }
        .opacity(finish.resigned || revealed.contains(match.human) ? 1 : 0)
        .font(typeSize.isAccessibilitySize ? .title3.bold() : .title2.bold())
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
        if let rating { ratingView(rating) } else { practiceBadge }
      }
      if let reason = match.humanExit, !finish.resigned {
        Text(reason).font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
          .fixedSize(horizontal: false, vertical: true)
          .opacity(revealed.contains(match.human) ? 1 : 0)
          .accessibilityIdentifier("result.exit")
      }
      if let scores = match.position.finalScores {
        VStack(spacing: 3) {
          ForEach(match.standings, id: \.self) { player in
            ScoreRow(
              match: match, player: player, rank: scores.place(of: player),
              score: scores[player], compact: compact, counted: counted.contains(player)
            )
            .offset(y: reduceMotion || revealed.contains(player) ? 0 : 9)
            .opacity(revealed.contains(player) ? 1 : 0)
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
        TableLine(table: model.rematchTable)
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

private nonisolated struct RatingRoll: View, Animatable {
  let previous: Int
  let change: Int
  var amount: Double

  var animatableData: Double {
    get { amount }
    set { amount = newValue }
  }

  var body: some View {
    let frame = RatingFrame(previous: previous, change: change, amount: amount)
    HStack(spacing: 6) {
      Text(max(previous, previous + change), format: .number)
        .hidden()
        .overlay(alignment: .trailing) { Text(frame.rating, format: .number) }
        .font(.title3.bold())
      Text(RatingDisplay.formattedChange(change))
        .hidden()
        .overlay(alignment: .trailing) {
          Text(RatingDisplay.formattedChange(frame.delta))
            .opacity(change == 0 || frame.delta != 0 ? 1 : 0)
        }
        .font(.subheadline.bold())
        .foregroundStyle(Palette.delta(change))
    }
    .contentTransition(.identity)
  }
}

private struct ScoreRow: View {
  let match: Match
  let player: Player
  let rank: Place
  let score: Int
  let compact: Bool
  let counted: Bool
  @Environment(\.reduceGameMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let state = match.position[player]
    let bonus = state.inventory.piecesLeft == 0
    let stacked = typeSize >= .xxLarge
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: Spacing.small) {
        Text(Words.rank(rank)).font(.caption.bold())
          .foregroundStyle(player == match.human ? Palette.ink : Palette.muted).frame(
            width: stacked ? nil : 36)
        if !typeSize.isAccessibilitySize { SeatName(player: player, table: match.table) }
        Spacer(minLength: 0)
        if bonus && !stacked {
          bonuses(state.inventory, alignment: .trailing)
        }
        Text(score, format: .number.sign(strategy: .always()))
          .hidden()
          .overlay(alignment: .trailing) {
            CountingPoints(points: counted || reduceMotion ? Double(score) : 0)
          }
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
    .font(.caption2.weight(.medium)).foregroundStyle(Palette.ink)
  }
}
