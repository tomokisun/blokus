import Foundation
import KadoRules

enum OpeningChoice: Sendable {
  case leader
  case d2

  struct Child {
    let index: Int
    let visits: Int
    let q: Double
  }

  func samples(_ position: Position) -> Bool {
    guard self == .d2 else { return false }
    let placed = Player.allCases.reduce(0) { count, player in
      count + Piece.allCases.count - position[player].inventory.piecesLeft
    }
    return placed < 2 * Player.allCases.count
  }

  static func draw(_ children: [Child], seed: UInt64) -> Int? {
    let budget = DeepPlacementSearch.Profile.extendedVisits
    guard let most = children.map(\.visits).max(),
      children.allSatisfy({ $0.visits > 0 && $0.q.isFinite }),
      children.reduce(0, { $0 + $1.visits }) == budget
    else { return nil }
    let supported = children.filter { Double($0.visits) >= 0.10 * Double(budget) }
    guard let high = supported.map(\.q).max() else { return nil }
    let eligible = supported.filter { high - $0.q <= 0.25 }
    let weights = eligible.map { child in
      Double(child.visits) / Double(most) * exp((child.q - high) / 0.13)
    }
    var random = RandomStream(seed: seed ^ 0xd134_2543_de82_ef95)
    let target = random.unit() * weights.reduce(0, +)
    var running = 0.0
    for (child, weight) in zip(eligible, weights) {
      running += weight
      if target < running { return child.index }
    }
    return eligible.last?.index
  }
}
