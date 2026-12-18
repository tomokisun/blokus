import SwiftUI

extension View {
  func panelSurface() -> some View {
    presentationBackground(.regularMaterial)
      .presentationDragIndicator(.visible)
      .presentationCornerRadius(30)
  }

  @ViewBuilder
  func expanding<ID: Hashable>(from source: ID, in namespace: Namespace.ID, reduced: Bool)
    -> some View
  {
    if reduced {
      transition(.opacity)
    } else {
      navigationTransition(.zoom(sourceID: source, in: namespace))
    }
  }
}

extension EnvironmentValues {
  var reduceGameMotion: Bool {
    #if DEBUG
      accessibilityReduceMotion || Motion.forcedReduction
    #else
      accessibilityReduceMotion
    #endif
  }
}

#if DEBUG
  extension Motion {
    fileprivate static let forcedReduction = ProcessInfo.processInfo.arguments.contains(
      "-reduce-motion")
  }
#endif
