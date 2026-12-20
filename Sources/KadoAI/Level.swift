public struct Level: RawRepresentable, Hashable, Comparable, CaseIterable, Codable, Sendable {
  private static let neural: [NeuralProfile] = [
    .preset(.immediate16), .preset(.reply16), .tree(.compactTree),
    .tree(.guidedTree, weights: .refined), .placement(.standard),
    .placement(.extended(opening: .d1)),
  ]
  private static let range = 1...(24 + neural.count)

  public static let strongestSearch = Level(rawValue: 24)!

  package var usesTerritory: Bool { rawValue > 20 }

  var neuralLevel: NeuralProfile? {
    guard self > Self.strongestSearch else { return nil }
    return Self.neural[rawValue - Self.strongestSearch.rawValue - 1]
  }

  public func decisionSeed(gameSeed: UInt64, afterPlacements count: Int) -> UInt64 {
    guard case .placement(.extended(opening: .d1)) = neuralLevel else {
      return gameSeed &+ UInt64(count)
    }
    var stream = RandomStream(seed: gameSeed)
    for _ in 0..<count { _ = stream.next() }
    return stream.next()
  }

  public var requiresSpatialModel: Bool {
    if case .placement = neuralLevel { return true }
    return false
  }

  public var isLongThink: Bool {
    switch neuralLevel {
    case .tree, .placement: true
    case .preset, nil: false
    }
  }

  public let rawValue: Int

  public init?(rawValue: Int) {
    guard Self.range.contains(rawValue) else { return nil }
    self.rawValue = rawValue
  }

  public static let allCases = range.compactMap(Level.init(rawValue:))
  public static let weakest = Level(rawValue: range.lowerBound)!
  public static let strongest = Level(rawValue: range.upperBound)!

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
