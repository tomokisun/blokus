import KadoAI
import KadoRules
import SwiftUI

struct CandidateDisplay: Equatable, Identifiable {
  let id: Int
  let move: Move
  let opacity: Double
  let resolving: Bool

  static func visible(_ report: ThinkingSnapshot?, choice: Move?) -> [Self] {
    if let choice { return [Self(id: 0, move: choice, opacity: 0.92, resolving: true)] }
    guard let report else { return [] }
    return report.candidates.prefix(3).enumerated().map { index, entry in
      let alpha =
        switch index {
        case 0: 0.54
        case 1: 0.235 + 0.11 * entry.strength
        default: 0.155 + 0.065 * entry.strength
        }
      return Self(id: index, move: entry.move, opacity: alpha, resolving: false)
    }
  }
}

struct ThinkingLayer: View {
  let model: GameModel
  let player: Player
  let rival: Bool
  let unit: CGFloat
  let followsHuman: Bool
  @State private var introduced = false
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    let visible =
      introduced || !followsHuman || model.hurrying || model.chosenReply != nil
      ? CandidateDisplay.visible(model.thinkingSnapshot, choice: model.chosenReply) : []
    ZStack(alignment: .topLeading) {
      ForEach(visible.reversed()) { item in
        let facing = item.move.orientation
        let origin = item.move.origin
        PieceTile(orientation: facing, player: player, unit: unit, mark: item.id == 0)
          .overlay {
            if !item.resolving {
              TileShape.piece(facing, unit: unit)
                .stroke(player.accent, lineWidth: max(1, unit * 0.065))
            }
          }
          .overlay(alignment: .topTrailing) {
            if item.id == 0 && rival {
              Image(systemName: "star.fill")
                .font(.system(size: min(13, unit * 0.54), weight: .bold))
                .foregroundStyle(Palette.medal)
                .padding(2).background(Palette.paper, in: Circle())
                .offset(x: -2, y: 2)
                .opacity(item.resolving ? 0 : 1)
            }
          }
          .id(reduced ? AnyHashable(item.move) : AnyHashable(facing))
          .opacity(item.opacity)
          .offset(x: CGFloat(origin.column) * unit, y: CGFloat(origin.row) * unit)
          .transition(.opacity)
      }
    }
    .frame(width: 20 * unit, height: 20 * unit, alignment: .topLeading)
    .animation(Motion.magnet.animation(reduced: reduced), value: visible)
    .onChange(of: visible.first?.move) { previous, leader in
      guard let leader, !model.humanOut, !model.skipping else { return }
      #if DEBUG
        MotionTrace.current?.mark("leaders", .magnet, detail: "\(player) \(leader.origin)")
      #endif
      if previous != nil { model.haptics.play(.candidate) }
    }
    .task {
      guard followsHuman else { return }
      do { try await Task.sleep(for: Rhythm.firstCandidates) } catch { return }
      introduced = true
    }
    .accessibilityHidden(true)
    .allowsHitTesting(false)
  }
}

struct ThinkingGauge: View {
  let model: GameModel
  let size: CGFloat
  let player: Player
  @State private var showProgress = false
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    let progress = model.thinkingSnapshot?.progress ?? 0
    let active = showProgress
    ZStack {
      if active {
        Circle().stroke(player.pigment.opacity(0.2), lineWidth: 1.6)
        Circle().trim(from: 0, to: progress)
          .stroke(player.accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .animation(reduced ? nil : Motion.progress.animation, value: progress)
      } else {
        Image(systemName: "hourglass").font(.system(size: size - 2, weight: .bold))
          .foregroundStyle(player.accent)
      }
    }
    .frame(width: size, height: size)
    .animation(Motion.dissolve.animation, value: active)
    .task {
      do { try await Task.sleep(for: .milliseconds(Rhythm.ringDelay)) } catch { return }
      if model.thinkingSnapshot?.progress != 1 { showProgress = true }
    }
  }
}
