struct TurnPace: Equatable, Sendable {
  let interval: Duration
  let resolution: Duration

  init(
    speed: ComputerSpeed, rival: Bool, hurrying: Bool, playingOut: Bool, opening: Bool = false,
    tempo: PlayingTempo = PlayingTempo()
  ) {
    if playingOut {
      interval = .milliseconds(100)
      resolution = .milliseconds(35)
    } else if hurrying {
      interval = opening ? Rhythm.openingDelay : .milliseconds(145)
      resolution = .milliseconds(55)
    } else {
      let base = tempo.interval(for: speed)
      switch speed {
      case .normal:
        interval = base + (rival ? .milliseconds(120) : .zero)
        resolution = .milliseconds(145)
      case .fast:
        interval = opening ? max(Rhythm.openingDelay, base) : base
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
