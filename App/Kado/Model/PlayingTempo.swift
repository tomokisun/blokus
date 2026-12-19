struct PlayingTempo: Codable, Sendable, Equatable {
  private var pace = 0

  init() {}

  mutating func record(_ activeTime: Duration) {
    guard activeTime > .zero, activeTime <= .seconds(60) else { return }
    let (seconds, attoseconds) = activeTime.components
    let milliseconds = Int(seconds) * 1000 + Int(attoseconds / 1_000_000_000_000_000)
    let target = min(100, max(-100, (milliseconds - 6000) / 50))
    let change = target - pace
    pace += change.signum() * ((abs(change) + 3) / 4)
  }

  mutating func hurry() {
    pace = max(-100, pace - 25)
  }

  func interval(for speed: ComputerSpeed) -> Duration {
    let range =
      switch speed {
      case .normal: pace < 0 ? 140 : 420
      case .fast: pace < 0 ? 60 : 160
      }
    return speed.interval + .milliseconds(range * pace / 100)
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    pace = try fields.decode(Int.self, forKey: .pace)
    guard (-100...100).contains(pace) else {
      throw DecodingError.dataCorruptedError(
        forKey: .pace, in: fields, debugDescription: "Invalid playing tempo")
    }
  }
}

struct TurnClock {
  private var began: ContinuousClock.Instant?
  private var elapsed = Duration.zero

  mutating func running(_ playing: Bool, at now: ContinuousClock.Instant = .now) {
    if playing {
      if began == nil { began = now }
    } else if let began {
      elapsed += now - began
      self.began = nil
    }
  }

  mutating func finish(at now: ContinuousClock.Instant = .now) -> Duration {
    running(false, at: now)
    defer { elapsed = .zero }
    return elapsed
  }
}
