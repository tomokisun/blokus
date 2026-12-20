import KadoMatchmaking
import KadoRules
import SwiftUI

struct PlayersHeader: View {
  let model: GameModel
  let live: Match
  @State private var previousTurn: Match?
  let speed: ComputerSpeed
  let compact: Bool
  let inspector: Namespace.ID
  @Binding var details: DetailDestination?
  let showMenu: () -> Void

  private var match: Match {
    if let previousTurn, live.history.last?.player == live.human,
      live.history.count == previousTurn.history.count + 1 && model.planning
    {
      return previousTurn
    }
    return live
  }

  var body: some View {
    let display = match
    HStack(spacing: 3) {
      ForEach(Player.allCases, id: \.self) { player in
        let status = SeatStatus(player, in: display)
        SeatButton(
          model: model, table: display.table, status: status, speed: speed,
          thinkingTurn: status.activity == .thinking ? display.history.count : nil,
          compact: compact, inspector: inspector, details: $details)
      }
      GlassControl(title: Words.menu, symbol: "ellipsis", action: showMenu)
        .matchedTransitionSource(id: "game.menu", in: inspector)
        .accessibilityIdentifier("game.menu")
        .disabled(live.isOver)
    }
    .task(id: live.history.count) {
      if live.isHumanTurn {
        previousTurn = live
      } else if live.history.last?.player == live.human {
        do { try await Task.sleep(for: Rhythm.seatChange) } catch { return }
        previousTurn = nil
      }
    }
  }
}

private struct SeatButton: View {
  let model: GameModel
  let table: ComputerTable
  let status: SeatStatus
  let speed: ComputerSpeed
  let thinkingTurn: Int?
  let compact: Bool
  let inspector: Namespace.ID
  @Binding var details: DetailDestination?
  @Environment(\.reduceGameMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .caption) private var unitSize: CGFloat = 11

  var body: some View {
    let player = status.player
    Button {
      model.haptics.play(.panel)
      details = .player(player)
    } label: {
      VStack(spacing: compact ? 3 : 4) {
        HStack(spacing: 3) {
          ColorMark(player: player, size: compact ? 12 : 15)
            .opacity(status.activity == .blocked ? 0.78 : 1)
          if let level = table[player] {
            Text(Words.levelUnit)
              .font(.system(size: min(unitSize, compact ? 14 : 16), weight: .semibold))
              .fixedSize()
            Text(level.rawValue, format: .number)
          } else {
            Text(Words.you)
              .minimumScaleFactor(0.30)
          }
        }
        .frame(maxHeight: .infinity)
        .padding(.horizontal, 3)
        ProgressTrack(status: status)
          .opacity(status.activity == .blocked ? 0.78 : 1)
          .frame(height: compact ? 5 : 6)
          .padding(.horizontal, 4)
        remaining
          .frame(maxHeight: .infinity)
      }
      .font(compact ? .footnote.bold() : .subheadline.bold())
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.42)
      .padding(.vertical, compact ? 4 : 6)
      .padding(.horizontal, 2)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        if status.active {
          SeatLight(player: player, thinking: status.activity == .thinking)
            .transition(.opacity)
        }
      }
      .animation(Motion.dissolve.animation, value: status.activity)
      .contentShape(Rectangle())
      .foregroundStyle(status.activity == .blocked ? Palette.muted : Palette.ink)
    }
    .buttonStyle(.plain)
    .matchedTransitionSource(id: DetailDestination.player(player), in: inspector)
    .accessibilityLabel(table.name(for: player))
    .accessibilityValue(status.value)
    .accessibilityHint(Words.showDetails)
    .accessibilityIdentifier("seat.\(player.rawValue)")
    .accessibilityAddTraits(status.active ? .isSelected : [])
  }

  private var remaining: some View {
    let symbol =
      switch status.activity {
      case .blocked: "lock.fill"
      case .complete: "checkmark.seal.fill"
      case .thinking: "hourglass"
      default: "square.stack.3d.up.fill"
      }
    return HStack(spacing: 4) {
      if status.activity == .thinking {
        ThinkingGauge(
          model: model, size: compact ? 14 : 16, player: status.player,
          extended: table[status.player]?.isLongThink == true
        )
        .id(thinkingTurn)
      } else {
        Image(systemName: symbol)
          .font(.system(size: compact ? 11 : 13, weight: .bold))
          .foregroundStyle(Palette.muted)
          .contentTransition(.opacity)
      }
      Text(status.inventory.piecesLeft, format: .number)
        .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
        .animation(
          (speed == .fast ? Motion.touch : .lift).animation(reduced: reduceMotion),
          value: status.inventory.piecesLeft)
      if status.player == table.rivalSeat {
        Image(systemName: "star.fill")
          .font(.system(size: compact ? 11 : 13, weight: .bold))
          .foregroundStyle(Palette.medal)
      }
    }
  }
}

private struct SeatLight: View {
  let player: Player
  let thinking: Bool
  @Environment(\.reduceGameMotion) private var reduced
  @State private var inhaling = false

  var body: some View {
    let peak = thinking && inhaling
    RoundedRectangle(cornerRadius: 15)
      .fill(player.pigment.opacity(peak ? 0.22 : 0.10))
      .strokeBorder(player.pigment.opacity(thinking && !peak ? 0.52 : 1), lineWidth: 1.5)
      .task {
        guard thinking, !reduced else { return }
        withAnimation(Motion.breathe.animation.repeatForever(autoreverses: true)) {
          inhaling = true
        }
      }
  }
}

struct ProgressTrack: View {
  let status: SeatStatus
  @Environment(\.reduceGameMotion) private var reduced
  @Environment(\.displayScale) private var displayScale
  var body: some View {
    GeometryReader { proxy in
      let width = SeatStatus.filledWidth(
        placed: status.placed, width: proxy.size.width, scale: displayScale)
      Rectangle().fill(Palette.ink.opacity(0.11))
        .overlay(alignment: .leading) {
          Rectangle().fill(status.player.pigment)
            .frame(width: width)
            .id(reduced ? status.placed : 0)
            .transition(.opacity)
            .animation(reduced ? nil : Motion.settle.animation, value: status.placed)
        }
        .clipShape(.rect(cornerRadius: 1.5))
        .animation(reduced ? Motion.dissolve.animation : nil, value: status.placed)
    }
    .accessibilityHidden(true)
  }
}
