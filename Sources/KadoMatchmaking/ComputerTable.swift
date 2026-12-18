import KadoAI
import KadoRules

public enum TableMode: String, CaseIterable, Codable, Sendable {
  case normal, relief, welcome
}

public struct ComputerTable: Hashable, Codable, Sendable {
  public let seating: Seating
  public let firstOther: Level
  public let rival: Level
  public let secondOther: Level

  public var human: Player { seating.human }
  public var rivalSeat: Player { seating.rival }
  public var computers: [Player] { Player.allCases.filter { $0 != human } }
  public var uniqueLeader: Bool { rival > firstOther && rival > secondOther }

  package init(
    firstOther: Level, rival: Level, secondOther: Level, seating: Seating = Seating(human: .blue)
  ) {
    self.firstOther = firstOther
    self.rival = rival
    self.secondOther = secondOther
    self.seating = seating
  }

  public func assigning(_ seats: Seating) -> Self {
    Self(firstOther: firstOther, rival: rival, secondOther: secondOther, seating: seats)
  }

  public subscript(player: Player) -> Level? {
    if player == human { return nil }
    if player == rivalSeat { return rival }
    return player == seating.firstOther ? firstOther : secondOther
  }

  private enum LegacyKey: CodingKey { case yellow, red, green }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    if values.contains(.seating) {
      self.init(
        firstOther: try values.decode(Level.self, forKey: .firstOther),
        rival: try values.decode(Level.self, forKey: .rival),
        secondOther: try values.decode(Level.self, forKey: .secondOther),
        seating: try values.decode(Seating.self, forKey: .seating))
    } else {
      let old = try decoder.container(keyedBy: LegacyKey.self)
      self.init(
        firstOther: try old.decode(Level.self, forKey: .yellow),
        rival: try old.decode(Level.self, forKey: .red),
        secondOther: try old.decode(Level.self, forKey: .green))
    }
  }

  #if DEBUG
    public static let neuralTable = ComputerTable(
      firstOther: Level(rawValue: 25)!, rival: Level(rawValue: 26)!,
      secondOther: Level(rawValue: 25)!)
  #endif
}

public struct TableOffsets: Equatable, Sendable {
  public let rival: Int
  public let firstOther: Int
  public let secondOther: Int

  package init(rival: Int, firstOther: Int, secondOther: Int) {
    self.rival = rival
    self.firstOther = firstOther
    self.secondOther = secondOther
  }
}

package struct LevelScale: Sendable {
  package let ratings: [Int]

  package init?(ratings: [Int]) {
    guard ratings.count == Level.allCases.count, ratings.first == 800,
      zip(ratings, ratings.dropFirst()).allSatisfy(<)
    else { return nil }
    self.ratings = ratings
  }

  package subscript(level: Level) -> Int { ratings[level.rawValue - 1] }

  package func closest(to target: Double) -> Level {
    Level.allCases.min { abs(Double(self[$0]) - target) < abs(Double(self[$1]) - target) }!
  }

  package func table(at rating: Double, offsets: TableOffsets) -> ComputerTable {
    ComputerTable(
      firstOther: closest(to: rating + Double(offsets.firstOther)),
      rival: closest(to: rating + Double(offsets.rival)),
      secondOther: closest(to: rating + Double(offsets.secondOther))
    )
  }
}
