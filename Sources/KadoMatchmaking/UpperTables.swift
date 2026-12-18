import KadoAI

extension TableMode {
  public func offsets(at rating: Double) -> TableOffsets {
    let start = Double(Level.allCases.dropLast().last!.elo)
    guard self != .welcome, rating > start else { return offsets }
    let limit = Double(Level.strongest.elo)
    let progress = min(1, (rating - start) / (limit - start))
    func reach(_ target: Level, from offset: Int) -> Int {
      let initial = start + Double(offset)
      let goal = initial + (Double(target.elo) - initial) * progress
      return Int((goal - min(rating, PlayerProfile.supportedRatings.upperBound)).rounded())
    }
    let first: Level = self == .normal ? .strongest : Level(rawValue: 26)!
    let second = Level(rawValue: self == .normal ? 27 : 26)!
    return TableOffsets(
      rival: reach(.strongest, from: offsets.rival),
      firstOther: reach(first, from: offsets.firstOther),
      secondOther: reach(second, from: offsets.secondOther))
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
