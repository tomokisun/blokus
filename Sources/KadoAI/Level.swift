public struct Level: RawRepresentable, Hashable, Comparable, CaseIterable, Codable, Sendable {
  private static let neural: [NeuralLevel] = [.immediate16, .reply16]
  private static let range = 1...(24 + neural.count)

  public static let strongestSearch = Level(rawValue: 24)!

  package var usesTerritory: Bool { rawValue > 20 }

  var neuralLevel: NeuralLevel? {
    guard self > Self.strongestSearch else { return nil }
    return Self.neural[rawValue - Self.strongestSearch.rawValue - 1]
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
