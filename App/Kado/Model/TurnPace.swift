struct TurnPace: Equatable, Sendable {
  let interval: Duration
  let resolution: Duration

  init(speed: ComputerSpeed, rival: Bool, hurrying: Bool, playingOut: Bool, opening: Bool = false) {
    if playingOut {
      interval = .milliseconds(100)
      resolution = .milliseconds(35)
    } else if hurrying {
      interval = opening ? Rhythm.openingDelay : .milliseconds(145)
      resolution = .milliseconds(55)
    } else {
      switch speed {
      case .normal:
        interval = speed.interval + (rival ? .milliseconds(120) : .zero)
        resolution = .milliseconds(145)
      case .fast:
        interval = opening ? max(Rhythm.openingDelay, speed.interval) : speed.interval
        resolution = .milliseconds(80)
      }
    }
  }

  func readingTime(after elapsed: Duration) -> Duration {
    max(.zero, interval - resolution - elapsed)
  }

  func decisionTime(after elapsed: Duration) -> Duration {
    min(resolution, max(.zero, .milliseconds(9_900) - elapsed))
  }
}
