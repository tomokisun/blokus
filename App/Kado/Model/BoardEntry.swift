import CoreGraphics

struct BoardEntry: Equatable {
  enum Source: Equatable { case play, resume, again }

  let source: Source
  let origin: CGRect

  var lightsCorners: Bool { source != .resume }
  var grows: Bool { source != .again && !origin.isEmpty }

  func translation(to board: CGRect, in screen: CGRect) -> CGSize {
    guard grows else { return .zero }
    return CGSize(
      width: origin.midX - screen.minX - board.midX,
      height: origin.midY - screen.minY - board.midY)
  }
}
