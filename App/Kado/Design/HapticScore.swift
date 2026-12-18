enum HapticCue: String, CaseIterable, Sendable {
  case touchDown, lift, cell, snap, illegal, edge, zoomLimit
  case rotate, flip, plan, place, springBack
  case computer, rival, candidate, yourTurn, blockedPlan, pass
  case play, playAgain, board, setting, lesson, panel, hurry
  case rank, score, rating, win, finish

  var motion: Motion {
    switch self {
    case .touchDown, .setting, .hurry, .score: .touch
    case .lift, .plan, .yourTurn, .lesson, .rank: .lift
    case .cell, .snap, .illegal, .edge, .zoomLimit, .candidate: .magnet
    case .rotate, .flip: .turn
    case .place, .springBack, .computer, .rival, .blockedPlan, .win: .settle
    case .play, .playAgain, .board, .panel: .travel
    case .pass, .finish: .dissolve
    case .rating: .roll
    }
  }

  var minimumInterval: Int {
    switch self {
    case .cell: 46
    case .snap, .rotate, .touchDown, .score, .rating: 76
    case .candidate: 260
    case .edge, .zoomLimit, .illegal: 180
    case .play, .playAgain, .board, .win, .finish: 500
    case .yourTurn, .pass, .lesson, .blockedPlan: 250
    default: 96
    }
  }

  var priority: Int {
    switch self {
    case .cell, .candidate: 0
    case .touchDown, .edge, .zoomLimit, .score, .rating: 1
    case .setting, .panel, .hurry, .lesson, .illegal: 2
    case .lift, .computer, .rival, .yourTurn, .play, .playAgain, .rank: 3
    case .rotate, .flip, .snap, .board, .pass, .plan: 4
    case .springBack, .blockedPlan, .win, .finish: 5
    case .place: 6
    }
  }
}

struct HapticPulse: Equatable, Codable, Sendable {
  let offset: Int
  let intensity: Float
  let sharpness: Float
  let attack: Int
  let decay: Int

  var duration: Int { attack + decay }

  init(_ offset: Int, _ intensity: Float, _ sharpness: Float, attack: Int = 0, decay: Int = 0) {
    self.offset = offset
    self.intensity = intensity
    self.sharpness = sharpness
    self.attack = attack
    self.decay = decay
  }
}

struct HapticScore: Hashable, Sendable {
  let cue: HapticCue
  let cells: Int

  init(_ cue: HapticCue, cells: Int = 1) {
    self.cue = cue
    self.cells = cue == .place ? min(5, max(1, cells)) : 1
  }

  static let all =
    HapticCue.allCases.map { HapticScore($0) } + (2...5).map { HapticScore(.place, cells: $0) }

  var pulses: [HapticPulse] {
    switch cue {
    case .touchDown: [.init(0, 0.17, 0.26)]
    case .lift: [.init(0, 0.33, 0.38, attack: 44, decay: 25)]
    case .cell: [.init(0, 0.10, 0.45)]
    case .snap: [.init(0, 0.47, 0.90)]
    case .illegal: [.init(0, 0.24, 0.10, attack: 6, decay: 31)]
    case .edge: [.init(0, 0.23, 0.18)]
    case .zoomLimit: [.init(0, 0.26, 0.22, attack: 8, decay: 37)]
    case .rotate: [.init(0, 0.44, 0.78)]
    case .flip: [.init(0, 0.35, 0.59), .init(65, 0.37, 0.84)]
    case .plan: [.init(0, 0.28, 0.56)]
    case .place:
      [.init(0, 0.79, 0.35), .init(11, 0.37, 0.14, attack: 4, decay: 36)]
        + (0..<(cells - 1)).map { .init(Rhythm.ripple($0), 0.27 - Float($0) * 0.043, 0.63) }
    case .springBack: [.init(0, 0.34, 0.17, attack: 28, decay: 58), .init(114, 0.16, 0.42)]
    case .computer: [.init(0, 0.23, 0.28)]
    case .rival: [.init(0, 0.28, 0.32), .init(42, 0.13, 0.77)]
    case .candidate: [.init(0, 0.085, 0.53)]
    case .yourTurn: [.init(0, 0.21, 0.40), .init(68, 0.30, 0.65)]
    case .blockedPlan: [.init(0, 0.32, 0.22), .init(77, 0.19, 0.15)]
    case .pass: [.init(0, 0.32, 0.47), .init(68, 0.21, 0.28), .init(139, 0.11, 0.10)]
    case .play: [.init(0, 0.46, 0.51)]
    case .playAgain: [.init(0, 0.50, 0.60), .init(51, 0.21, 0.36)]
    case .board:
      [.init(0, 0.34, 0.29, attack: 82, decay: 62)]
        + (0..<4).map { .init(Rhythm.openingCorner($0), 0.21 + Float($0) * 0.025, 0.56) }
    case .setting: [.init(0, 0.24, 0.74)]
    case .lesson: [.init(0, 0.21, 0.46), .init(62, 0.34, 0.72)]
    case .panel: [.init(0, 0.18, 0.40)]
    case .hurry: [.init(0, 0.20, 0.68)]
    case .rank: [.init(0, 0.36, 0.38)]
    case .score: [.init(0, 0.11, 0.50)]
    case .rating: [.init(0, 0.15, 0.69)]
    case .win:
      [.init(0, 0.24, 0.34), .init(82, 0.36, 0.45), .init(160, 0.49, 0.57), .init(242, 0.67, 0.75)]
    case .finish: [.init(0, 0.32, 0.21, attack: 9, decay: 52)]
    }
  }

  var busyTime: Int {
    pulses.reduce(0) { max($0, $1.offset + max(33, $1.duration)) }
  }
}

struct HapticMixer {
  enum Output: String, Sendable { case start, replace, merged, throttled, muted }

  private var last = [HapticCue: Int]()
  private var active: (priority: Int, until: Int)?

  mutating func request(_ score: HapticScore, at milliseconds: Int, mode: HapticMode) -> Output {
    guard mode != .off else { return .muted }
    let cue = score.cue
    if let previous = last[cue], milliseconds - previous < cue.minimumInterval { return .throttled }
    let busy = active.map { milliseconds < $0.until } ?? false
    if busy, let active, cue.priority <= active.priority { return .merged }
    last[cue] = milliseconds
    active = (cue.priority, milliseconds + score.busyTime)
    return busy ? .replace : .start
  }
}
