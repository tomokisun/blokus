import KadoAI
import KadoRules

public enum TableMode: String, CaseIterable, Codable, Sendable {
  case normal, relief, welcome
}

public struct ComputerTable: Hashable, Codable, Sendable {
  public static let rivalSeat = Player.red

  public let yellow: Level
  public let red: Level
  public let green: Level

  #if DEBUG
    public static let neuralTable = ComputerTable(
      yellow: Level(rawValue: 25)!, red: Level(rawValue: 26)!, green: Level(rawValue: 25)!)
  #endif

  public var rival: Level { red }

  public subscript(player: Player) -> Level? {
    switch player {
    case .blue: nil
    case .yellow: yellow
    case .red: red
    case .green: green
    }
  }
}

public struct TableOffsets: Equatable, Sendable {
  public let rival: Int
  public let yellow: Int
  public let green: Int

  package init(rival: Int, yellow: Int, green: Int) {
    self.rival = rival
    self.yellow = yellow
    self.green = green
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
      yellow: closest(to: rating + Double(offsets.yellow)),
      red: closest(to: rating + Double(offsets.rival)),
      green: closest(to: rating + Double(offsets.green))
    )
  }
}
