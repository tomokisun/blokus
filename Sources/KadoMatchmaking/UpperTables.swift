import KadoAI

extension TableMode {
  public func offsets(at rating: Double) -> TableOffsets {
    let base = offsets
    let start = Double(Level.strongestSearch.elo)
    guard self == .normal, rating > start else { return base }
    let end = Double(Level(rawValue: 25)!.elo)
    let fraction = min(1, (rating - start) / (end - start))
    func interpolate(_ value: Int, to target: Int) -> Int {
      Int((Double(value) + fraction * Double(target - value)).rounded())
    }
    return TableOffsets(
      rival: base.rival,
      yellow: interpolate(base.yellow, to: 50),
      green: interpolate(base.green, to: 0))
  }
}
