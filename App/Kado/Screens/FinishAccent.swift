import KadoRules
import SwiftUI

struct FinishAccent: View {
  let human: Player
  let won: Bool
  @State private var launched = false
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    GeometryReader { proxy in
      let width = proxy.size.width
      if won {
        ForEach(Player.allCases, id: \.self) { color in
          let index = color.rawValue
          let left = index.isMultiple(of: 2)
          let outside = index < 2
          let direction: CGFloat = left ? -1 : 1
          let start = width * (left ? 0.205 : 0.795)
          let distance = width * (outside ? 0.117 : -0.047)
          let lifted = reduced || launched
          let gain: CGFloat = outside ? 1 : 0.85
          ZStack {
            Circle().fill(color.pigment).frame(width: 4, height: 4).offset(x: -17, y: 12)
            PieceTile(
              orientation: Piece.v3.initialOrientation, player: color, unit: 9 * gain, mark: false)
            Capsule().fill(color.pigment).frame(width: 3, height: 8).rotationEffect(.degrees(30))
              .offset(x: 15, y: -15)
          }
          .rotationEffect(
            .degrees(reduced ? 0 : launched ? Double(index) * 90 + 18 : Double(index) * 90 - 35)
          )
          .scaleEffect(reduced || launched ? 1 : 0.56)
          .position(
            x: start + (lifted ? direction * distance : 0),
            y: lifted ? (outside ? -56 : -94) : 3
          )
          .modifier(ArcLight(progress: launched ? 1 : 0, reduced: reduced))
          .animation(
            Motion.roll.animation.delay(Double(HapticScore(.win).pulses[index].offset) / 1000),
            value: launched)
        }
      } else {
        Capsule()
          .fill(human.pigment.opacity(0.75))
          .frame(width: min(width * 0.26, 100), height: 3)
          .scaleEffect(x: launched || reduced ? 1 : 0.7)
          .position(x: width / 2, y: 4)
          .modifier(ArcLight(progress: launched ? 1 : 0, reduced: true))
          .animation(Motion.roll.animation, value: launched)
      }
    }
    .onAppear { launched = true }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private nonisolated struct ArcLight: ViewModifier, Animatable {
  var progress: Double
  let reduced: Bool
  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }
  func body(content: Content) -> some View {
    let time = min(1, max(0, progress))
    content
      .offset(y: reduced ? 0 : -19 * sin(time * .pi))
      .opacity(min(1, time * 6, (1 - time) * 3.2))
  }
}

nonisolated struct CountingPoints: View, Animatable {
  var points: Double

  var animatableData: Double {
    get { points }
    set { points = newValue }
  }

  var body: some View {
    Text(Int(points.rounded()), format: .number.sign(strategy: .always()))
  }
}
