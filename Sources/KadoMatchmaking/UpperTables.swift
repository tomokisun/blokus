import KadoAI

extension TableMode {
  public func offsets(at rating: Double) -> TableOffsets {
    let base = offsets
    let start = Double(Level.strongestSearch.elo)
    guard self == .normal, rating > start else { return base }
    let end = Double(Level(rawValue: 25)!.elo)
    let ratings = LevelScale.calibrated.ratings
    let lower = Double(ratings[ratings.count - 3])
    let upper = Double(ratings[ratings.count - 2])

    func interpolate(_ from: Int, to: Int, between low: Double, and high: Double) -> Int {
      let fraction = min(1, max(0, (rating - low) / (high - low)))
      return Int((Double(from) + fraction * Double(to - from)).rounded())
    }

    let yellow = interpolate(base.yellow, to: 50, between: start, and: end)
    let green = interpolate(base.green, to: 0, between: start, and: end)
    return TableOffsets(
      rival: base.rival,
      yellow: yellow,
      green: interpolate(green, to: yellow, between: lower, and: upper))
  }
}

#if DEBUG
  extension ComputerTable {
    public static let longThinkTable = ComputerTable(
      yellow: .strongest, red: .strongest, green: .strongest)
  }
#endif
