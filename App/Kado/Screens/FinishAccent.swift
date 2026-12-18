import KadoRules
import SwiftUI

struct FinishAccent: View {
  let human: Player
  let won: Bool
  let onStart: () -> Void
  @State private var launched = false
  @Environment(\.reduceGameMotion) private var reduced

  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var fading = false

  var body: some View {
    GeometryReader { proxy in
      let width = proxy.size.width
      let side = min(78, width * 0.19)
      let room = proxy.frame(in: .global).minY
      if won && room > 164 && !typeSize.isAccessibilitySize {
        Emblem(side: side, entrance: .victory, onAssembly: start)
          .padding(13)
          .background(Palette.paper.opacity(0.92), in: .rect(cornerRadius: 24))
          .glassEffect(.regular, in: .rect(cornerRadius: 24))
          .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
          .scaleEffect(reduced ? 1 : fading ? 0.97 : launched ? 1 : 0.78)
          .opacity(fading ? 0 : launched ? 1 : 0)
          .position(x: width / 2, y: -min(121, room - 60))
          .animation(Motion.settle.animation(reduced: reduced), value: launched)
          .animation(Motion.lift.animation(reduced: reduced), value: fading)
      } else {
        HStack(spacing: 3) {
          ForEach(won ? Player.allCases : [human], id: \.self) { player in
            Capsule().fill(player.pigment)
          }
        }
        .frame(width: min(width * 0.30, 118), height: 4)
        .position(x: width / 2, y: 6)
        .scaleEffect(x: launched || reduced ? 1 : 0.7)
        .opacity(fading ? 0 : launched ? 0.86 : 0)
        .animation(Motion.lift.animation(reduced: reduced), value: launched)
        .animation(Motion.travel.animation(reduced: reduced), value: fading)
        .onAppear {
          start()
          #if DEBUG
            MotionTrace.current?.mark("accent-line", .lift)
          #endif
        }
      }
    }
    .task(id: launched) {
      guard launched else { return }
      do { try await Task.sleep(for: .milliseconds(won ? 970 : 430)) } catch { return }
      fading = true
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func start() {
    guard !launched else { return }
    launched = true
    onStart()
  }
}

nonisolated struct CountingPoints: View, Animatable {
  var points: Double

  var animatableData: Double {
    get { points }
    set { points = newValue }
  }

  var body: some View {
    Text(Int(points.rounded()), format: .number.sign(strategy: .always(includingZero: false)))
  }
}
