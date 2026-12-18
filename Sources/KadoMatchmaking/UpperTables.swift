import KadoAI

private struct UpperTableTarget: Sendable {
  let rating: Double
  let firstOther: Double
  let secondOther: Double

  init(proxy: Int, firstOther: Int, secondOther: Int) {
    rating = Double(Level(rawValue: proxy)!.elo)
    self.firstOther = Double(Level(rawValue: firstOther)!.elo)
    self.secondOther = Double(Level(rawValue: secondOther)!.elo)
  }

  init(at rating: Double, offsets: TableOffsets) {
    self.rating = rating
    firstOther = rating + Double(offsets.firstOther)
    secondOther = rating + Double(offsets.secondOther)
  }
}

extension TableMode {
  private static let upperTargets = [
    UpperTableTarget(proxy: 25, firstOther: 26, secondOther: 25),
    UpperTableTarget(proxy: 26, firstOther: 26, secondOther: 26),
    UpperTableTarget(proxy: 27, firstOther: 27, secondOther: 28),
    UpperTableTarget(proxy: 28, firstOther: 27, secondOther: 28),
  ]

  public func offsets(at rating: Double) -> TableOffsets {
    let base = offsets
    let start = Double(Level.strongestSearch.elo)
    guard self == .normal, rating > start else { return base }
    let skill = min(rating, PlayerProfile.supportedRatings.upperBound)
    func targets(firstOther: Double, secondOther: Double) -> TableOffsets {
      TableOffsets(
        rival: base.rival, firstOther: Int((firstOther - skill).rounded()),
        secondOther: Int((secondOther - skill).rounded()))
    }

    var previous = UpperTableTarget(at: start, offsets: base)
    for next in Self.upperTargets {
      if skill <= next.rating {
        let fraction = (skill - previous.rating) / (next.rating - previous.rating)
        return targets(
          firstOther: previous.firstOther + fraction * (next.firstOther - previous.firstOther),
          secondOther: previous.secondOther + fraction * (next.secondOther - previous.secondOther))
      }
      previous = next
    }
    return targets(firstOther: previous.firstOther, secondOther: previous.secondOther)
  }
}

#if DEBUG
  extension ComputerTable {
    public static let mixedLongTable = ComputerTable(
      firstOther: Level(rawValue: 27)!, rival: Level(rawValue: 28)!,
      secondOther: Level(rawValue: 27)!)

    public static let longThinkTable = ComputerTable(
      firstOther: .strongest, rival: .strongest, secondOther: .strongest)
  }
#endif
