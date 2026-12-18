import KadoRules
import SwiftUI

struct HistoryLayer: View, Equatable {
  let moves: [Ply]
  let human: Player
  let unit: CGFloat
  let animatedFrom: Int
  let speed: ComputerSpeed
  var clearing = false

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(moves) { ply in
        PlayedTile(
          ply: ply, unit: unit, animate: ply.id >= animatedFrom,
          latest: ply.id == moves.last?.id, human: human == ply.player, speed: speed
        )
        .offset(x: CGFloat(ply.move.origin.column) * unit, y: CGFloat(ply.move.origin.row) * unit)
        .opacity(clearing ? 0 : 1)
        .animation(
          Motion.dissolve.animation.delay(clearing ? Rhythm.clearDelay(for: ply.move.origin) : 0),
          value: clearing)
      }
    }
    .frame(width: unit * 20, height: unit * 20, alignment: .topLeading)
    .accessibilityHidden(true)
  }
}

private struct PlayedTile: View {
  let ply: Ply
  let unit: CGFloat
  let animate: Bool
  let latest: Bool
  let human: Bool
  let speed: ComputerSpeed
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var landed = false
  @State private var rippling = false

  var body: some View {
    PieceTile(orientation: ply.move.orientation, player: ply.player, unit: unit, outlined: latest)
      .animation(Motion.dissolve.animation, value: latest)
      .overlay(alignment: .topLeading) {
        if rippling {
          CellWave(facing: ply.move.orientation, unit: unit, human: human, reduced: reduced)
        }
      }
      .modifier(Landing(progress: !animate || landed ? 1 : 0, unit: unit, reduced: reduced))
      .task {
        guard animate, !landed else { return }
        #if DEBUG
          MotionTrace.current?.mark(
            "settle", .settle, detail: "\(ply.id) \(ply.player) \(ply.move.piece)")
        #endif
        rippling = true
        let motion: Motion = !human && speed == .fast ? .touch : .settle
        withAnimation(motion.animation(reduced: reduced)) { landed = true }
        do { try await Task.sleep(for: Motion.travel.duration) } catch { return }
        rippling = false
      }
  }
}

private nonisolated struct Landing: ViewModifier, Animatable {
  var progress: Double
  let unit: CGFloat
  let reduced: Bool

  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  func body(content: Content) -> some View {
    let time = min(1, max(0, progress))
    let pressure = sin(.pi * time) * (1 - time)
    content
      .scaleEffect(
        x: reduced ? 1 : 0.98 + 0.02 * time + 0.09 * pressure,
        y: reduced ? 1 : 1 - 0.13 * pressure
      )
      .offset(y: reduced ? 0 : -unit * 0.17 * pow(1 - time, 4))
      .opacity(1 - (1 - time) * (reduced ? 0.55 : 0.12))
  }
}

private struct CellWave: View {
  let facing: Orientation
  let unit: CGFloat
  let human: Bool
  let reduced: Bool
  @State private var finished = false

  var body: some View {
    let center = TileGeometry.all[facing]!.center
    let cells = facing.cells.sorted { distance($0, to: center) < distance($1, to: center) }
    ZStack(alignment: .topLeading) {
      ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
        let delay = index == 0 ? 0.0 : Double(Rhythm.ripple(index - 1)) / 1000
        Circle().fill(.white)
          .frame(width: unit, height: unit)
          .scaleEffect(reduced ? 0.82 : finished ? 1.32 : 0.36)
          .modifier(Glint(progress: finished ? 1 : 0, human: human))
          .offset(x: CGFloat(cell.column) * unit, y: CGFloat(cell.row) * unit)
          .animation(Motion.dissolve.animation.delay(delay), value: finished)
      }
    }
    .frame(
      width: CGFloat(facing.width) * unit, height: CGFloat(facing.height) * unit,
      alignment: .topLeading
    )
    .clipShape(
      TileShape(
        contour: TileGeometry.all[facing]!.contour, unit: unit, gap: 0.55, radius: unit * 0.19)
    )
    .onAppear { finished = true }
  }

  private func distance(_ cell: Cell, to center: Cell) -> Int {
    abs(cell.row - center.row) + abs(cell.column - center.column)
  }
}

private nonisolated struct Glint: ViewModifier, Animatable {
  var progress: Double
  let human: Bool
  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }
  func body(content: Content) -> some View {
    content.opacity(sin(progress * .pi) * (human ? 0.52 : 0.24))
  }
}
