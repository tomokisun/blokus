public enum Place: Int, CaseIterable, Codable, Sendable {
  case first = 1
  case second, third, fourth
}

public typealias Scores = Seats<Int>

extension Scores {
  public func pairwisePoints(for player: Player, against opponent: Player) -> Double {
    if self[player] == self[opponent] { return 0.5 }
    return self[player] > self[opponent] ? 1 : 0
  }

  public func place(of player: Player) -> Place {
    let better = Player.allCases.count { self[$0] > self[player] }
    return Place(rawValue: better + 1)!
  }

  public func sharesPlace(_ player: Player) -> Bool {
    Player.allCases.contains { $0 != player && self[$0] == self[player] }
  }

  public func isLast(_ player: Player) -> Bool {
    Player.allCases.allSatisfy { self[$0] >= self[player] }
  }

  public var standings: [Player] {
    Player.allCases.sorted { self[$0] > self[$1] }
  }
}
