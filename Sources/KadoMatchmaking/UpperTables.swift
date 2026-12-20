import KadoAI

private struct TableAnchor {
  let rating: Double
  let rival: Double
  let firstOther: Double
  let secondOther: Double

  init(_ proxy: Int, using offsets: TableOffsets) {
    rating = Double(Level(rawValue: proxy)!.elo)
    rival = rating + Double(offsets.rival)
    firstOther = rating + Double(offsets.firstOther)
    secondOther = rating + Double(offsets.secondOther)
  }

  init(_ proxy: Int, rival: Int, firstOther: Int, secondOther: Int) {
    rating = Double(Level(rawValue: proxy)!.elo)
    self.rival = Double(Level(rawValue: rival)!.elo)
    self.firstOther = Double(Level(rawValue: firstOther)!.elo)
    self.secondOther = Double(Level(rawValue: secondOther)!.elo)
  }

  func offsets(at estimate: Double, after lower: Self) -> TableOffsets {
    let progress = min(1, (estimate - lower.rating) / (rating - lower.rating))
    func relative(_ from: Double, _ to: Double) -> Int {
      let target = from + (to - from) * progress
      let chosen = LevelScale.calibrated.closest(to: target)
      return Int((Double(chosen.elo) - estimate).rounded())
    }
    return TableOffsets(
      rival: relative(lower.rival, rival),
      firstOther: relative(lower.firstOther, firstOther),
      secondOther: relative(lower.secondOther, secondOther))
  }
}

extension TableMode {
  private static let normalTargets: [TableAnchor] = [
    TableAnchor(27, using: TableMode.normal.offsets),
    TableAnchor(28, rival: 29, firstOther: 28, secondOther: 24),
    TableAnchor(29, rival: 30, firstOther: 28, secondOther: 26),
    TableAnchor(30, rival: 30, firstOther: 30, secondOther: 28),
  ]

  private static let reliefTargets: [TableAnchor] = [
    TableAnchor(27, using: TableMode.relief.offsets),
    TableAnchor(28, rival: 28, firstOther: 26, secondOther: 26),
    TableAnchor(29, rival: 29, firstOther: 27, secondOther: 26),
    TableAnchor(30, rival: 30, firstOther: 28, secondOther: 28),
  ]

  public func offsets(at rating: Double) -> TableOffsets {
    guard self != .welcome else { return offsets }
    let targets = self == .normal ? Self.normalTargets : Self.reliefTargets
    guard rating > targets[0].rating else { return offsets }
    let upper = targets.firstIndex { $0.rating >= rating } ?? targets.count - 1
    return targets[upper].offsets(
      at: min(rating, PlayerProfile.supportedRatings.upperBound), after: targets[upper - 1])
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
