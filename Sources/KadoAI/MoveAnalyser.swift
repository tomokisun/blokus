import KadoRules

public struct MoveDecision: Sendable {
  public let position: Position
  public let player: Player
  public let chosenIndex: Int
  public let deadline: ContinuousClock.Instant?
  let placements: [Placement]

  public var legalMoves: [Move] { placements.map(\.move) }
  public var piecesPlaced: Int { Piece.allCases.count - position[player].inventory.piecesLeft }

  public func checkCancellation() throws {
    try MoveAnalysis.checkBudget(deadline)
  }
}

public struct MoveEvaluation: Sendable {
  let values: [Double]
  let forecastOrder: [Int]

  public init(values: [Double], forecastOrder: [Int] = []) {
    self.values = values
    self.forecastOrder = forecastOrder
  }
}

public struct MoveAnalyser: Sendable {
  public typealias Evaluator = @Sendable (MoveDecision) async throws -> MoveEvaluation

  public let identifier: String
  private let evaluate: Evaluator

  public init(identifier: String, evaluate: @escaping Evaluator) {
    self.identifier = identifier
    self.evaluate = evaluate
  }

  @concurrent
  public func analyze(
    _ move: Move, in position: Position,
    until deadline: ContinuousClock.Instant? = .now.advanced(by: .milliseconds(250))
  ) async throws -> MoveAnalysis {
    try MoveAnalysis.checkBudget(deadline)
    guard let player = position.turn else { throw RuleViolation.gameOver }
    if let violation = position.violation(for: move) { throw violation }
    let placements = position.placements()
    let chosen = placements.firstIndex { $0.move == move }!
    let decision = MoveDecision(
      position: position, player: player, chosenIndex: chosen, deadline: deadline,
      placements: placements)
    try decision.checkCancellation()
    let result = try await evaluate(decision)
    try decision.checkCancellation()
    let order = result.forecastOrder
    guard result.values.count == placements.count, result.values.allSatisfy(\.isFinite),
      order.allSatisfy(placements.indices.contains), Set(order).count == order.count
    else { throw MoveAnalysis.AnalysisError.invalidEvaluation }
    let forecast =
      order.isEmpty
      ? nil : 1 - Double(order.firstIndex(of: chosen) ?? order.count) / Double(order.count)
    let field = Evaluation(position, for: player)
    let development = placements.map { field.value(of: $0, skill: 1) }
    let agreement =
      decision.piecesPlaced < 8 && placements.count > 3
      ? try ReplySearch(position: position, player: player, forecast: nil)
        .matches(chosen, placements: placements, values: development, deadline: deadline) : nil
    let analysis = MoveAnalysis(
      player: player, move: move, piecesPlaced: decision.piecesPlaced, values: result.values,
      chosen: chosen, matchesReplySearch: agreement, analyserID: identifier,
      development: .init(values: development, chosen: chosen), forecastPercentile: forecast)
    try decision.checkCancellation()
    return analysis
  }
}
