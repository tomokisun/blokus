public enum Place: Int, CaseIterable, Codable, Sendable {
  case first = 1
  case second, third, fourth
}

public typealias Scores = Seats<Int>

extension Scores {
  public func place(of player: Player) -> Place {
    let better = Player.allCases.count { self[$0] > self[player] }
    return Place(rawValue: better + 1)!
  }

  public var standings: [Player] {
    Player.allCases.sorted { self[$0] > self[$1] }
  }
}
