import KadoRules

public struct MoveAnalysis: Equatable, Codable, Sendable {
  package static let replyCandidateLimit = 16

  public enum AnalysisError: Error, Equatable {
    case deadlineExceeded, invalidEvaluation
  }

  public enum Phase: String, Codable, Sendable {
    case opening, middle, endgame
  }

  public let player: Player
  public let move: Move
  public let piecesPlaced: Int
  public let legalMoveCount: Int
  public let rankPercentile: Double
  public let normalizedLoss: Double
  public let isForced: Bool
  public let matchesReplySearch: Bool?

  public let analyserID: String?
  public let valueLoss: Double?
  public let forecastPercentile: Double?
  public let development: Quality?

  public struct Quality: Equatable, Codable, Sendable {
    public let rankPercentile: Double
    public let normalizedLoss: Double
    public let valueLoss: Double
    let spread: Double

    init(values: [Double], chosen: Int) {
      let score = values[chosen]
      let count = Double(values.count)
      let mean = values.reduce(0, +) / count
      let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / count
      spread = variance.squareRoot()
      let better = values.count { $0 > score + 1e-9 }
      rankPercentile = 1 - Double(better) / max(1, count - 1)
      valueLoss = values.max()! - score
      normalizedLoss = spread < 0.1 ? 0 : valueLoss / spread
    }
  }

  public var phase: Phase {
    switch piecesPlaced {
    case ..<4: .opening
    case ..<8: .middle
    default: .endgame
    }
  }

  @concurrent
  public static func analyze(
    _ move: Move, in position: Position,
    until deadline: ContinuousClock.Instant? = .now.advanced(by: .milliseconds(250))
  ) async throws -> Self {
    try await MoveAnalyser.reference.analyze(move, in: position, until: deadline)
  }

  static func checkBudget(_ deadline: ContinuousClock.Instant?) throws {
    try Task.checkCancellation()
    if let deadline, .now >= deadline { throw AnalysisError.deadlineExceeded }
  }

  init(
    player: Player, move: Move, piecesPlaced: Int, values: [Double], chosen: Int,
    matchesReplySearch: Bool? = nil,
    analyserID: String = MoveAnalyser.reference.identifier,
    development: Quality? = nil, forecastPercentile: Double? = nil
  ) {
    self.player = player
    self.move = move
    self.piecesPlaced = piecesPlaced
    self.matchesReplySearch = matchesReplySearch
    legalMoveCount = values.count
    self.analyserID = analyserID
    self.development = development
    self.forecastPercentile = forecastPercentile
    let quality = Quality(values: values, chosen: chosen)
    isForced = values.count <= 3 || quality.spread < 0.1
    rankPercentile = quality.rankPercentile
    normalizedLoss = quality.normalizedLoss
    valueLoss = quality.valueLoss
  }
}

extension ReplySearch {
  static func leadingIndices(in values: [Double], width: Int) -> [Int] {
    var candidates = [Int]()
    candidates.reserveCapacity(width + 1)
    for index in values.indices {
      if candidates.count == width, values[index] <= values[candidates[width - 1]] { continue }
      let rank = candidates.firstIndex { values[index] > values[$0] } ?? candidates.count
      candidates.insert(index, at: rank)
      if candidates.count > width { candidates.removeLast() }
    }
    return candidates
  }

  func matches(
    _ chosen: Int, placements: [Placement], values: [Double], deadline: ContinuousClock.Instant?
  ) throws -> Bool {
    let width = min(MoveAnalysis.replyCandidateLimit, placements.count)
    let candidates = Self.leadingIndices(in: values, width: width)
    guard let index = candidates.firstIndex(of: chosen) else { return false }
    let choices = candidates.map { Choice(placement: placements[$0], priority: values[$0]) }
    return try prefers(index, among: choices, deadline: deadline)
  }
}
