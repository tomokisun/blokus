import SwiftUI

struct BoardGrowth: ViewModifier {
  let entry: BoardEntry?
  let board: CGRect
  let screen: CGRect
  let open: Bool
  @Environment(\.reduceGameMotion) private var reduced

  func body(content: Content) -> some View {
    let collapsed = !open && !reduced && entry?.grows == true
    let origin = entry?.origin ?? .zero
    let shift = entry?.translation(to: board, in: screen) ?? .zero
    content
      .scaleEffect(collapsed ? 0.75 : 1)
      .overlay { Palette.tint.opacity(collapsed ? 1 : 0).allowsHitTesting(false) }
      .clipShape(
        BoardWindow(
          width: collapsed ? min(board.width, origin.width) : board.width,
          height: collapsed ? origin.height : board.height,
          radius: collapsed ? origin.height / 2 : board.width / 40)
      )
      .animation(Motion.lift.animation(reduced: reduced), value: open)
      .offset(collapsed ? shift : .zero)
      .opacity(reduced && !open ? 0 : 1)
      .animation(Motion.travel.animation(reduced: reduced), value: open)
  }
}

private struct BoardWindow: Shape {
  var width: CGFloat
  var height: CGFloat
  var radius: CGFloat
  var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
    get { .init(.init(width, height), radius) }
    set {
      width = newValue.first.first
      height = newValue.first.second
      radius = newValue.second
    }
  }

  func path(in rect: CGRect) -> Path {
    let window = CGRect(
      x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    return Path(roundedRect: window, cornerRadius: radius, style: .continuous)
  }
}
