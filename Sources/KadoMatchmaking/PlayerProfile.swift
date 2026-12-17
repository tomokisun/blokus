import Foundation
import KadoAI
import KadoRules

extension Level {
  public var elo: Int { LevelScale.calibrated[self] }
}

public struct PlacementCounts: Equatable, Codable, Sendable {
  public private(set) var first = 0
  public private(set) var second = 0
  public private(set) var third = 0
  public private(set) var fourth = 0

  mutating func record(_ place: Place) {
    switch place {
    case .first: first += 1
    case .second: second += 1
    case .third: third += 1
    case .fourth: fourth += 1
    }
  }
}

public struct RatingChange: Equatable, Sendable {
  public let placement: Place
  public let previous: Double
  public let current: Double

  public var delta: Double { current - previous }
}

public struct PlayerProfile: Equatable, Codable, Sendable {
  public private(set) var rating: Double
  public private(set) var placements = PlacementCounts()
  public private(set) var consecutiveFourths = 0

  public init() {
    rating = Double(Level(rawValue: 4)!.elo)
  }

  public var gamesPlayed: Int {
    placements.first + placements.second + placements.third + placements.fourth
  }

  public var tableMode: TableMode {
    if gamesPlayed == 0 { return .welcome }
    return consecutiveFourths >= 2 ? .relief : .normal
  }

  public var nextTable: ComputerTable {
    LevelScale.calibrated.table(at: rating, offsets: tableMode.offsets)
  }

  @discardableResult
  public mutating func finish(_ scores: Scores, against table: ComputerTable) -> RatingChange {
    update(placement: scores.place(of: .blue), against: table) {
      scores.pairwisePoints(for: .blue, against: $0)
    }
  }

  @discardableResult
  public mutating func resign(against table: ComputerTable) -> RatingChange {
    update(placement: .fourth, against: table) { _ in 0 }
  }

  private mutating func update(
    placement: Place, against table: ComputerTable, points: (Player) -> Double
  ) -> RatingChange {
    let previous = rating
    let k = gamesPlayed < 5 ? 64.0 : 32.0
    var residual = 0.0
    for opponent in Player.allCases where opponent != .blue {
      let difference = Double(table[opponent]!.elo) - previous
      let expectation = 1 / (1 + pow(10.0, difference / 400))
      residual += points(opponent) - expectation
    }
    rating += k * residual / 3
    placements.record(placement)
    consecutiveFourths = placement == .fourth ? consecutiveFourths + 1 : 0
    return RatingChange(placement: placement, previous: previous, current: rating)
  }
}
