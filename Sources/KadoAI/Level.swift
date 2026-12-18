public struct Level: RawRepresentable, Hashable, Comparable, CaseIterable, Codable, Sendable {
  private static let range = 1...24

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
