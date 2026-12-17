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

  private var old: Int { Int(finish.previousRating.rounded()) }
  private var new: Int { Int(model.profile.rating.rounded()) }

  var body: some View {
    GeometryReader { geometry in
      let compact = geometry.size.height < 700
      VStack {
        Spacer(minLength: typeSize.isAccessibilitySize ? 0 : geometry.size.height * 0.22)
        ViewThatFits(in: .vertical) {
          summary(compact: compact)
          ScrollView { summary(compact: compact) }
        }
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 32))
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

  private func summary(compact: Bool) -> some View {
    VStack(spacing: compact ? 12 : 18) {
      let layout =
        typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
      layout {
        HStack(spacing: 8) {
          if match.rank(of: .blue) == .first {
            Image(systemName: "trophy.fill").foregroundStyle(Palette.medal)
          }
          Text(Words.heading(match.rank(of: .blue)))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("result.placement")
        }
        .font(.title2.bold()).compactLine()
        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
        HStack(spacing: 6) {
          Text(counted ? new : old, format: .number)
            .font(.title3.bold())
            .contentTransition(.numericText(countsDown: new < old))
          Text(counted ? new - old : 0, format: .number.sign(strategy: .always()))
            .font(.subheadline.bold())
            .foregroundStyle(new < old ? Palette.warning : Palette.gain)
            .contentTransition(.numericText(countsDown: new < old))
        }
        .monospacedDigit().compactLine()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Words.ratingChange)
        .accessibilityValue(
          [new.formatted(), (new - old).formatted(.number.sign(strategy: .always()))].joined(
            separator: ", "))
      }
      VStack(spacing: 3) {
        ForEach(match.standings, id: \.self) { player in
          ScoreRow(match: match, player: player, compact: compact)
        }
      }
      Divider()
      VStack(spacing: compact ? 8 : 12) {
        Text(Words.nextTable).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
        TableLine(table: model.profile.nextTable)
      }
      HStack(spacing: 12) {
        GlassControl(title: Words.home, symbol: "house") { model.home() }
          .accessibilityIdentifier("result.home")
        PrimaryButton(title: Words.again, symbol: "arrow.clockwise") { model.play() }
          .accessibilityIdentifier("result.again")
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, compact ? 16 : 22)
  }
}

private struct ScoreRow: View {
  let match: Match
  let player: Player
  let compact: Bool

  var body: some View {
    let state = match.position[player]
    let resigned = player == .blue && match.finish?.resigned == true
    HStack(spacing: Spacing.small) {
      Text(Words.rank(match.rank(of: player))).font(.caption.bold())
        .foregroundStyle(Palette.muted).frame(width: 36)
      SeatName(player: player, table: match.table)
      Spacer(minLength: 0)
      if resigned {
        Text(Words.resigned).font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
      } else {
        if state.inventory.piecesLeft == 0 {
          VStack(alignment: .trailing, spacing: 0) {
            Text(Words.allBonus)
            if state.inventory.lastPiece == .monomino { Text(Words.lastBonus) }
          }
          .font(.caption2.weight(.medium)).foregroundStyle(Palette.muted)
        }
        Text(state.score, format: .number.sign(strategy: .always()))
          .font(.headline.monospacedDigit().bold())
          .frame(minWidth: 38, alignment: .trailing)
          .accessibilityLabel(Words.points(state.score))
      }
    }
    .compactLine()
    .padding(.horizontal, 10)
    .frame(minHeight: compact ? 36 : 42)
    .background(
      Player.blue.pigment.opacity(player == .blue ? 0.10 : 0),
      in: RoundedRectangle(cornerRadius: 12)
    )
    .accessibilityElement(children: .combine)
  }
}
