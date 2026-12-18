import KadoAI

private struct UpperTableTarget: Sendable {
  let rating: Double
  let yellow: Double
  let green: Double

  init(blue: Int, yellow: Int, green: Int) {
    rating = Double(Level(rawValue: blue)!.elo)
    self.yellow = Double(Level(rawValue: yellow)!.elo)
    self.green = Double(Level(rawValue: green)!.elo)
  }

  init(at rating: Double, offsets: TableOffsets) {
    self.rating = rating
    yellow = rating + Double(offsets.yellow)
    green = rating + Double(offsets.green)
  }
}

extension TableMode {
  private static let upperTargets = [
    UpperTableTarget(blue: 25, yellow: 26, green: 25),
    UpperTableTarget(blue: 26, yellow: 26, green: 26),
    UpperTableTarget(blue: 27, yellow: 27, green: 28),
    UpperTableTarget(blue: 28, yellow: 27, green: 28),
  ]

  public func offsets(at rating: Double) -> TableOffsets {
    let base = offsets
    let start = Double(Level.strongestSearch.elo)
    guard self == .normal, rating > start else { return base }
    let skill = min(rating, PlayerProfile.supportedRatings.upperBound)
    func targets(yellow: Double, green: Double) -> TableOffsets {
      TableOffsets(
        rival: base.rival, yellow: Int((yellow - skill).rounded()),
        green: Int((green - skill).rounded()))
    }

    var previous = UpperTableTarget(at: start, offsets: base)
    for next in Self.upperTargets {
      if skill <= next.rating {
        let fraction = (skill - previous.rating) / (next.rating - previous.rating)
        return targets(
          yellow: previous.yellow + fraction * (next.yellow - previous.yellow),
          green: previous.green + fraction * (next.green - previous.green))
      }
      previous = next
    }
    return targets(yellow: previous.yellow, green: previous.green)
  }
}

#if DEBUG
  extension ComputerTable {
    public static let longThinkTable = ComputerTable(
      yellow: .strongest, red: .strongest, green: .strongest)
  }
#endif
