import KadoAI
import KadoRules
import SwiftUI

struct CandidateDisplay: Equatable, Identifiable {
  let id: Int
  let move: Move
  let opacity: Double
  let resolving: Bool
  var outlineProgress: Double?

  static func lineWidth(for unit: CGFloat) -> CGFloat { max(1, unit * 0.065) }

  static func leaderOpacity(progress: Double) -> Double { 0.50 + 0.19 * progress }

  static func visible(_ report: ThinkingSnapshot?, choice: Move?, extended: Bool = false) -> [Self]
  {
    if let choice { return [Self(id: 0, move: choice, opacity: 0.92, resolving: true)] }
    guard let report else { return [] }
    return report.candidates.prefix(3).enumerated().map { index, entry in
      let alpha =
        switch index {
        case 0: extended ? leaderOpacity(progress: report.progress) : 0.54
        case 1: 0.235 + 0.11 * entry.strength
        default: 0.155 + 0.065 * entry.strength
        }
      return Self(
        id: index, move: entry.move, opacity: alpha, resolving: false,
        outlineProgress: extended && index == 0 ? report.progress : nil)
    }
  }
}

struct RivalMark: View {
  let unit: CGFloat

  private let symbol = "star.fill"
  private var pointSize: CGFloat { min(13, unit * 0.54) }

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: pointSize, weight: .bold))
      .foregroundStyle(Palette.medal)
      .padding(2).background(Palette.paper, in: Circle())
      .offset(x: -2, y: 2)
  }

  func badge(in area: CGRect, traits: UITraitCollection) -> CALayer? {
    let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .bold)
    let gold = UIColor(Palette.medal).resolvedColor(with: traits)
    guard
      let star = UIImage(systemName: symbol, withConfiguration: config)?
        .withTintColor(gold, renderingMode: .alwaysOriginal)
    else { return nil }
    let diameter = max(star.size.width, star.size.height) + 4
    let size = CGSize(width: diameter, height: diameter)
    let format = UIGraphicsImageRendererFormat(for: traits)
    let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
      context.cgContext.setFillColor(UIColor(Palette.paper).resolvedColor(with: traits).cgColor)
      context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
      star.draw(
        at: CGPoint(x: (diameter - star.size.width) / 2, y: (diameter - star.size.height) / 2))
    }
    let layer = CALayer()
    layer.contents = image.cgImage
    layer.contentsScale = image.scale
    layer.frame = CGRect(
      x: area.maxX - diameter - 2, y: area.minY + 2, width: diameter, height: diameter)
    return layer
  }
}

struct CandidateTile: View {
  let item: CandidateDisplay
  let player: Player
  let rival: Bool
  let unit: CGFloat

  var body: some View {
    let facing = item.move.orientation
    PieceTile(
      orientation: facing, player: player, unit: unit, mark: item.id == 0
    )
    .overlay {
      if !item.resolving {
        let edge = TileShape.piece(facing, unit: unit)
        let width = CandidateDisplay.lineWidth(for: unit)
        edge.stroke(player.accent, lineWidth: width)
        if let progress = item.outlineProgress {
          edge.trim(from: 0, to: progress)
            .stroke(Palette.ink.opacity(0.8), style: StrokeStyle(lineWidth: width, lineCap: .round))
            .animation(Motion.progress.animation, value: progress)
        }
      }
    }
    .overlay(alignment: .topTrailing) {
      if item.id == 0 && rival {
        RivalMark(unit: unit)
          .opacity(item.resolving ? 0 : 1)
      }
    }
  }
}

struct ThinkingLayer: View {
  private struct Leader: Equatable {
    let player: Player
    let move: Move
  }

  let model: GameModel
  let player: Player?
  let extended: Bool
  let rival: Bool
  let unit: CGFloat
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    let visible =
      player == nil
      ? []
      : CandidateDisplay.visible(
        model.thinkingSnapshot, choice: model.chosenReply, extended: extended)
    let lead = player.flatMap { seat in visible.first.map { Leader(player: seat, move: $0.move) } }
    Group {
      if reduced {
        CandidateFade(items: visible, player: player, rival: rival, unit: unit)
      } else if let player {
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
    .onChange(of: lead, initial: true) { previous, leader in
      guard let leader, !model.humanOut, !model.skipping else { return }
      #if DEBUG
        MotionTrace.current?.mark(
          "leaders", .magnet,
          detail: "\(leader.player) \(leader.move.origin.row),\(leader.move.origin.column)")
      #endif
      if previous?.player == leader.player, previous?.move != leader.move {
        model.haptics.play(.candidate)
      }
    }
    .accessibilityHidden(true)
    .allowsHitTesting(false)
  }
}

struct ThinkingGauge: View {
  let model: GameModel
  let size: CGFloat
  let player: Player
  let extended: Bool
  @State private var showProgress = false
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    let progress = model.chosenReply == nil ? (model.thinkingSnapshot?.progress ?? 0) : 1
    let running = model.thinking == player
    let active = running && showProgress && progress > 0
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
    .task(id: running) {
      showProgress = false
      guard running else { return }
      do { try await Task.sleep(for: Rhythm.ringDelay(extended: extended)) } catch { return }
      if model.chosenReply == nil && model.thinkingSnapshot?.progress != 1 { showProgress = true }
    }
  }
}
