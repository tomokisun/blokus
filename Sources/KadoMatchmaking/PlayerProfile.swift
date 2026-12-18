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

public struct RatingChange: Equatable, Codable, Sendable {
  public let placement: Place
  public let previous: Double
  public let current: Double

  public var delta: Double { current - previous }
}

public struct PlayerProfile: Equatable, Codable, Sendable {
  public static let startingLevel = Level(rawValue: 4)!
  public static let measuringGames = 5

  public private(set) var rating: Double
  public private(set) var placements = PlacementCounts()
  public private(set) var consecutiveFourths = 0
  public private(set) var lastChange: RatingChange?
  private var measurement: SkillMeasurement?

  public init() {
    rating = Double(Self.startingLevel.elo)
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    rating = try values.decode(Double.self, forKey: .rating)
    placements = try values.decode(PlacementCounts.self, forKey: .placements)
    consecutiveFourths = try values.decode(Int.self, forKey: .consecutiveFourths)
    lastChange = try values.decodeIfPresent(RatingChange.self, forKey: .lastChange)
    measurement = try values.decodeIfPresent(SkillMeasurement.self, forKey: .measurement)
    guard rating.isFinite else {
      throw DecodingError.dataCorruptedError(
        forKey: .rating, in: values, debugDescription: "The rating must be finite")
    }
    var total = 0
    for count in [placements.first, placements.second, placements.third, placements.fourth] {
      guard count >= 0, count < Int.max - total else {
        throw DecodingError.dataCorruptedError(
          forKey: .placements, in: values, debugDescription: "Invalid placement history")
      }
      total += count
    }
    guard (0...placements.fourth).contains(consecutiveFourths),
      placements.fourth < total || consecutiveFourths == total
    else {
      throw DecodingError.dataCorruptedError(
        forKey: .consecutiveFourths, in: values,
        debugDescription: "Inconsistent fourth-place streak")
    }
    if let lastChange, total == 0 || lastChange.current != rating || !lastChange.delta.isFinite {
      throw DecodingError.dataCorruptedError(
        forKey: .lastChange, in: values, debugDescription: "Inconsistent rating change")
    }
    if let measurement,
      !(1..<Self.measuringGames).contains(total)
        || !(0...SkillMeasurement().variance).contains(measurement.variance)
        || measurement.variance == 0
    {
      throw DecodingError.dataCorruptedError(
        forKey: .measurement, in: values, debugDescription: "Invalid measuring state")
    }
  }

  public var gamesPlayed: Int {
    placements.first + placements.second + placements.third + placements.fourth
  }

  public var measuringProgress: Int { min(gamesPlayed, Self.measuringGames) }
  public var isMeasuring: Bool { gamesPlayed < Self.measuringGames }
  public var shownRating: Double? { isMeasuring ? nil : rating }
  public var ratingEstimate: Double { rating }

  public var tableMode: TableMode {
    if gamesPlayed == 0 { return .welcome }
    return consecutiveFourths >= 2 ? .relief : .normal
  }

  public var nextTable: ComputerTable {
    LevelScale.calibrated.table(at: ratingEstimate, offsets: tableMode.offsets)
  }

  @discardableResult
  public mutating func finish(_ scores: Scores, against table: ComputerTable) -> RatingChange {
    finish(scores, against: table, analyses: [])
  }

  @discardableResult
  public mutating func finish(
    _ scores: Scores, against table: ComputerTable, analyses: [MoveAnalysis]
  ) -> RatingChange {
    let performance = GamePerformance(analyses: analyses)
    return update(placement: scores.place(of: .blue), against: table, performance: performance) {
      scores.pairwisePoints(for: .blue, against: $0)
    }
  }

  @discardableResult
  public mutating func resign(against table: ComputerTable) -> RatingChange {
    update(placement: .fourth, against: table, performance: nil) { _ in 0 }
  }

  private mutating func update(
    placement: Place, against table: ComputerTable, performance: GamePerformance?,
    points: (Player) -> Double
  ) -> RatingChange {
    let previous = rating
    if isMeasuring, performance != nil || measurement != nil {
      var state = measurement ?? SkillMeasurement()
      rating = state.estimate(
        from: previous, performance: performance, against: table, points: points)
      measurement = state
    } else {
      let evidence = RatingEvidence(at: previous, against: table, points: points)
      rating +=
        isMeasuring
        ? 64 * evidence.residual
        : evidence.measuredChange(at: previous, placement: placement, performance: performance)
    }
    placements.record(placement)
    if !isMeasuring { measurement = nil }
    consecutiveFourths = placement == .fourth ? consecutiveFourths + 1 : 0
    let change = RatingChange(placement: placement, previous: previous, current: rating)
    lastChange = change
    return change
  }
}
