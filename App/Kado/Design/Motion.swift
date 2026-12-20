import KadoRules
import SwiftUI

enum Motion: String, CaseIterable, Sendable {
  case touch, magnet, lift, turn, settle, travel, dissolve, roll, progress, breathe

  var seconds: Double {
    switch self {
    case .touch: 0.16
    case .magnet: 0.115
    case .lift: 0.24
    case .turn: 0.30
    case .settle: 0.34
    case .travel: 0.48
    case .dissolve: 0.16
    case .roll: 0.58
    case .progress: 0.12
    case .breathe: 0.78
    }
  }

  var bounce: Double? {
    switch self {
    case .touch: 0.06
    case .magnet: 0.04
    case .lift: 0.16
    case .turn: 0.08
    case .settle: 0.19
    case .travel: 0.08
    case .dissolve, .roll, .progress, .breathe: nil
    }
  }

  var animation: Animation {
    if let bounce { return .spring(duration: seconds, bounce: bounce) }
    switch self {
    case .progress: return .linear(duration: seconds)
    case .roll: return .easeOut(duration: seconds)
    default: return .easeInOut(duration: seconds)
    }
  }

  func animation(reduced: Bool) -> Animation {
    reduced ? Motion.dissolve.animation : animation
  }

  var duration: Duration { .seconds(seconds) }
}

enum Rhythm {
  static func openingCorner(_ index: Int) -> Int { 210 + index * 82 }
  static func ripple(_ index: Int) -> Int { 58 + index * 38 }
  static func clearDelay(for cell: Cell) -> Double {
    Double(cell.row + Cell.boardSize - 1 - cell.column) * 0.0045
  }
  static let seatChange = Duration.milliseconds(ripple(0))
  static let firstCandidates = Duration.milliseconds(ripple(1))
  static let hurryControl = Duration.milliseconds(ripple(2))
  static let handover = 108
  static let lesson = 238
  static let clearing = Duration.milliseconds(370)
  static let openingDelay = Duration.milliseconds(550)
  static let firstTurn = 562
  static let rankStep = 215
  static let rankLead = 310
  static let countTick = 82
  static let ratingLead = countTick + Int(Motion.touch.seconds * 1_000) + 24
  static let ratingTick = Int(((Motion.roll.seconds - Motion.touch.seconds) * 1_000 / 5).rounded())
  static let finishLead = 160
  static let planNotice = 1600
  static let shortFadeSeconds = Motion.dissolve.seconds / 2
  static var shortFade: Animation { .easeInOut(duration: shortFadeSeconds) }
  static let reminder = Duration.seconds(3)
  static func ringDelay(extended: Bool) -> Duration {
    extended ? Motion.dissolve.duration : .milliseconds(410)
  }
  static let review = Duration.milliseconds(800)
}

extension AnyTransition {
  static var stripExchange: Self {
    .asymmetric(
      insertion: .opacity.animation(Rhythm.shortFade.delay(Rhythm.shortFadeSeconds)),
      removal: .opacity.animation(Rhythm.shortFade))
  }
}

extension View {
  func resultTransition(reduced: Bool) -> some View {
    transition(
      reduced
        ? .opacity
        : .asymmetric(
          insertion: .move(edge: .bottom).combined(with: .opacity),
          removal: .offset(y: Spacing.large).combined(with: .opacity)))
  }
}
