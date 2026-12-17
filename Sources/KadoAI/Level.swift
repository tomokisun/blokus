public struct Level: RawRepresentable, Hashable, Comparable, CaseIterable, Codable, Sendable {
  public let rawValue: Int

  public init?(rawValue: Int) {
    guard (1...20).contains(rawValue) else { return nil }
    self.rawValue = rawValue
  }

  public static let allCases = (1...20).compactMap(Level.init(rawValue:))
  public static let weakest = Level(rawValue: 1)!
  public static let strongest = Level(rawValue: 20)!

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
