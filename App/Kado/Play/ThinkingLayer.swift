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

struct CandidateTile: View {
  let item: CandidateDisplay
  let player: Player
  let rival: Bool
  let unit: CGFloat
  var increasedContrast: Bool?

  var body: some View {
    let facing = item.move.orientation
    PieceTile(
      orientation: facing, player: player, unit: unit, mark: item.id == 0,
      increasedContrast: increasedContrast
    )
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
  }
}

struct ThinkingLayer: View {
  let model: GameModel
  let player: Player
  let rival: Bool
  let unit: CGFloat
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    let visible = CandidateDisplay.visible(model.thinkingSnapshot, choice: model.chosenReply)
    Group {
      if reduced {
        CandidateFade(items: visible, player: player, rival: rival, unit: unit)
      } else {
        ZStack(alignment: .topLeading) {
          ForEach(visible.reversed()) { item in
            let facing = item.move.orientation
            let origin = item.move.origin
            CandidateTile(item: item, player: player, rival: rival, unit: unit)
              .id(facing)
              .opacity(item.opacity)
              .offset(x: CGFloat(origin.column) * unit, y: CGFloat(origin.row) * unit)
              .transition(.opacity)
          }
        }
        .animation(Motion.magnet.animation, value: visible)
      }
    }
    .frame(width: 20 * unit, height: 20 * unit, alignment: .topLeading)
    .onChange(of: visible.first?.move, initial: true) { previous, leader in
      guard let leader, !model.humanOut, !model.skipping else { return }
      #if DEBUG
        MotionTrace.current?.mark(
          "leaders", .magnet, detail: "\(player) \(leader.origin.row),\(leader.origin.column)")
      #endif
      if let previous, previous != leader { model.haptics.play(.candidate) }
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
