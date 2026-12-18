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

  var validatedTotal: Int? {
    var total = 0
    for count in [first, second, third, fourth] {
      guard (0...(PlayerProfile.maximumGames - total)).contains(count) else { return nil }
      total += count
    }
    return total
  }

  fileprivate mutating func record(_ place: Place) {
    switch place {
    case .first: first += 1
    case .second: second += 1
    case .third: third += 1
    case .fourth: fourth += 1
    }
  }
}

public struct RatingChange: Equatable, Codable, Sendable {
  public let human: Player
  public let placement: Place
  public let previous: Double
  public let current: Double

  public var delta: Double { current - previous }
}

extension RatingChange {
  public init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    human = try fields.decodeIfPresent(Player.self, forKey: .human) ?? .blue
    placement = try fields.decode(Place.self, forKey: .placement)
    previous = try fields.decode(Double.self, forKey: .previous)
    current = try fields.decode(Double.self, forKey: .current)
  }
}

public struct PlayerProfile: Equatable, Codable, Sendable {
  public static let supportedRatings = -10_000.0...10_000.0
  public static let startingLevel = Level(rawValue: 4)!
  public static let measuringGames = 5
  public static let maximumGames = 1_000_000
  public static let minimumResignationDecisions = 8

  public private(set) var rating: Double
  public private(set) var placements = PlacementCounts()
  public private(set) var consecutiveFourths = 0
  public private(set) var measuringProgress = 0
  public private(set) var lastChange: RatingChange?
  private(set) var measurement: SkillMeasurement?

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
    guard Self.supportedRatings.contains(rating) else {
      throw DecodingError.dataCorruptedError(
        forKey: .rating, in: values, debugDescription: "Rating outside the supported range")
    }
    guard let total = placements.validatedTotal else {
      throw DecodingError.dataCorruptedError(
        forKey: .placements, in: values, debugDescription: "Invalid placement history")
    }
    guard (0...placements.fourth).contains(consecutiveFourths),
      placements.fourth < total || consecutiveFourths == total
    else {
      throw DecodingError.dataCorruptedError(
        forKey: .consecutiveFourths, in: values,
        debugDescription: "Inconsistent fourth-place streak")
    }
    if let lastChange,
      total == 0 || lastChange.current != rating
        || !Self.supportedRatings.contains(lastChange.previous)
    {
      throw DecodingError.dataCorruptedError(
        forKey: .lastChange, in: values, debugDescription: "Inconsistent rating change")
    }
    let legacyProgress = min(total, Self.measuringGames)
    measuringProgress =
      try values.decodeIfPresent(Int.self, forKey: .measuringProgress) ?? legacyProgress
    guard (0...legacyProgress).contains(measuringProgress) else {
      throw DecodingError.dataCorruptedError(
        forKey: .measuringProgress, in: values, debugDescription: "Invalid measuring progress")
    }
    if let measurement,
      !(1..<Self.measuringGames).contains(measuringProgress)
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

  public var canRecordGame: Bool {
    guard let total = placements.validatedTotal else { return false }
    return total < Self.maximumGames && (0...placements.fourth).contains(consecutiveFourths)
  }

  public var isMeasuring: Bool { measuringProgress < Self.measuringGames }
  public var shownRating: Double? { isMeasuring ? nil : rating }
  public var ratingEstimate: Double { rating }

  public var tableMode: TableMode {
    if consecutiveFourths >= 2 { return .relief }
    return measuringProgress == 0 ? .welcome : .normal
  }

  public var nextTable: ComputerTable {
    LevelScale.calibrated.table(at: ratingEstimate, offsets: tableMode.offsets(at: ratingEstimate))
  }

  @discardableResult
  public mutating func finish(_ scores: Scores, against table: ComputerTable) -> RatingChange {
    finish(scores, against: table, analyses: [])
  }

  @discardableResult
  public mutating func finish(
    _ scores: Scores, against table: ComputerTable, analyses: [MoveAnalysis]
  ) -> RatingChange {
    guard canRecordGame else { return unchanged(scores.place(of: table.human), for: table.human) }
    let performance = GamePerformance(analyses: analyses, for: table.human)
    return update(
      placement: scores.place(of: table.human), against: table, performance: performance,
      isLast: scores.isLast(table.human)
    ) {
      scores.pairwisePoints(for: table.human, against: $0)
    }
  }

  @discardableResult
  public mutating func resign(
    against table: ComputerTable, analyses: [MoveAnalysis] = []
  ) -> RatingChange {
    guard canRecordGame else { return unchanged(.fourth, for: table.human) }
    let performance = GamePerformance(analyses: analyses, for: table.human)
    let qualifies = (performance?.decisionCount ?? 0) >= Self.minimumResignationDecisions
    if isMeasuring && !qualifies {
      return record(.fourth, previous: rating, for: table.human)
    }
    return update(placement: .fourth, against: table, performance: performance, isLast: true) { _ in
      0
    }
  }

  private mutating func update(
    placement: Place, against table: ComputerTable, performance: GamePerformance?,
    isLast: Bool, points: (Player) -> Double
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
        : evidence.measuredChange(at: previous, performance: performance)
    }
    if isMeasuring { measuringProgress += 1 }
    if !isMeasuring {
      measurement = nil
      if placement == .first { rating = max(previous, rating) }
      if isLast { rating = min(previous, rating) }
    }
    return record(placement, previous: previous, for: table.human)
  }

  private func unchanged(_ placement: Place, for human: Player) -> RatingChange {
    RatingChange(human: human, placement: placement, previous: rating, current: rating)
  }

  private mutating func record(_ placement: Place, previous: Double, for human: Player)
    -> RatingChange
  {
    placements.record(placement)
    consecutiveFourths = placement == .fourth ? consecutiveFourths + 1 : 0
    let change = RatingChange(
      human: human, placement: placement, previous: previous, current: rating)
    lastChange = change
    return change
  }
}
