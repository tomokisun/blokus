import Foundation
import KadoRules

package enum OpeningChoice: Sendable {
  case leader
  case d1

  package func samples(_ position: Position) -> Bool {
    guard self == .d1, let actor = position.turn else { return false }
    return position[actor].inventory.piecesLeft == 21
  }

  package struct Child: Sendable, Decodable {
    package let index: Int
    package let visits: Int
    package let q: Double

    package init(index: Int, visits: Int, q: Double) {
      self.index = index
      self.visits = visits
      self.q = q
    }
  }

  package static func pick(
    _ children: [Child], winner: Int, seed: UInt64, budget: Int = 4_096
  ) -> Int {
    guard budget > 0, let most = children.map(\.visits).max(), most > 0,
      children.allSatisfy({ $0.visits > 0 && $0.q.isFinite }),
      children.reduce(0, { $0 + $1.visits }) == budget
    else { return winner }
    let supported = children.filter { Double($0.visits) >= 0.10 * Double(budget) }
    guard let high = supported.map(\.q).max() else { return winner }
    let eligible = supported.filter { high - $0.q <= 0.25 }
    let weights = eligible.map { child in
      Double(child.visits) / Double(most) * exp((child.q - high) / 0.13)
    }
    var rng = RandomStream(seed: seed ^ 0xd134_2543_de82_ef95)
    let target = rng.unit() * weights.reduce(0, +)
    var running = 0.0
    for (child, weight) in zip(eligible, weights) {
      running += weight
      if target < running { return child.index }
    }
    return eligible.last?.index ?? winner
  }
}
