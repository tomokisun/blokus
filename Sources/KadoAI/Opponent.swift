import KadoRules

public struct Opponent: Sendable {
  @TaskLocal package static var offlineSkillCalibration = false

  #if DEBUG
    public enum NeuralEvent: Sendable {
      case positionsEvaluated(Int)
      case treeCreated
      case treeReleased
      case searchCompleted(visits: Int, capped: Bool)
      case fallback
    }

    @TaskLocal public static var traceNeural: (@Sendable (NeuralEvent) -> Void)?
  #endif

  package struct ModelUnavailable: Error {}

  public let level: Level

  public init(level: Level) { self.level = level }

  @concurrent
  public func chooseMove(in position: Position, seed: UInt64) async throws -> Move? {
    try await decide(in: position, seed: seed, parallelReplies: true, reports: nil)
  }

  @concurrent
  package func chooseMove(in position: Position, seed: UInt64, parallelReplies: Bool) async throws
    -> Move?
  {
    try await decide(in: position, seed: seed, parallelReplies: parallelReplies, reports: nil)
  }

  @concurrent
  func decide(
    in position: Position, seed: UInt64, parallelReplies: Bool, reports: ThinkingReports?
  ) async throws -> Move? {
    try Task.checkCancellation()
    guard let player = position.turn else { return nil }
    if level.usesTerritory {
      let limit = Self.offlineSkillCalibration ? SearchLimit(deadline: nil) : .live
      if let tier = level.neuralLevel {
        do {
          guard let service = await LiveOpponents.shared.current else {
            throw ModelUnavailable()
          }
          return try await NeuralOpponent(level: tier, evaluator: service).chooseMove(
            in: position, seed: seed, limit: limit, reports: reports)
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          try Task.checkCancellation()
          if Self.offlineSkillCalibration { throw error }
          #if DEBUG
            Self.traceNeural?(.fallback)
          #endif
        }
      }
      let move = try tournamentMove(
        in: position, player: player, seed: seed, limit: limit, reports: reports)
      try Task.checkCancellation()
      return move
    }
    var random = RandomStream(seed: seed)
    let style = PlayingStyle(level: level, random: &random)
    let choices = try shortlist(
      in: position, for: player, style: style, random: &random, reports: reports)
    try Task.checkCancellation()
    let endgame =
      level.rawValue >= 19
      && position[player].inventory.piecesLeft <= (level.rawValue == 20 ? 13 : 9)
    let forecast =
      endgame
      ? FinishForecast(player: player, seed: seed, trials: level.rawValue == 20 ? 5 : 2) : nil
    let search = ReplySearch(position: position, player: player, forecast: forecast)
    let result = try await search.select(
      from: choices, parallel: parallelReplies && !Self.offlineSkillCalibration, reports: reports)
    try Task.checkCancellation()
    return result?.move
  }

  @concurrent
  package func teachingMove(in position: Position, seed: UInt64) async throws -> Move? {
    try Task.checkCancellation()
    guard let player = position.turn else { return nil }
    if let tier = level.neuralLevel {
      guard let model = await LiveOpponents.shared.current else { throw SearchLimit.Expired() }
      return try await NeuralOpponent(level: tier, evaluator: model).chooseMove(
        in: position, seed: seed, limit: SearchLimit(deadline: nil))
    }
    precondition((21...24).contains(level.rawValue))
    return try tournamentMove(
      in: position, player: player, seed: seed, limit: SearchLimit(deadline: nil))
  }

  private func tournamentMove(
    in position: Position, player: Player, seed: UInt64, limit: SearchLimit,
    reports: ThinkingReports? = nil
  ) throws -> Move {
    let plan = SearchPlan(
      level: min(level, .strongestSearch).rawValue, pieces: position[player].inventory.piecesLeft)
    let search = TournamentSearch(
      position: position, player: player, plan: plan, limit: limit, reports: reports)
    return try search.select(seed: seed)
  }

  private func shortlist(
    in position: Position, for player: Player, style: PlayingStyle, random: inout RandomStream,
    reports: ThinkingReports?
  ) throws -> [Choice] {
    let field = Evaluation(position, for: player)
    var moves = position.placements()
    let opening = position[player].inventory.piecesLeft >= 19
    if level == .weakest {
      let selected = familiarPiece(in: moves, opening: opening, random: &random)
      moves.removeAll { $0.orientation.piece != selected }
    }
    let count = min(moves.count, style.sampleLimit)
    let keep = reports == nil ? style.width : max(3, style.width)
    var best: [Choice] = []
    best.reserveCapacity(keep + 1)
    for index in 0..<count {
      if index.isMultiple(of: 64) { try Task.checkCancellation() }
      if count < moves.count {
        moves.swapAt(index, index + random.index(below: moves.count - index))
      }
      let move = moves[index]
      let conservative = opening && move.orientation.piece.size < 3
      let value = field.value(of: move, skill: style.skill) - (conservative ? 18 : 0)
      let comfort = level == .weakest ? distanceFromHome(move, player: player) * 0.28 : 0
      let priority = value - comfort + style.temperature * random.gumbel()
      if best.count == keep, priority <= best[best.count - 1].priority { continue }
      let offset = best.firstIndex { priority > $0.priority } ?? best.count
      best.insert(Choice(placement: move, priority: priority), at: offset)
      if best.count > keep { best.removeLast() }
    }
    if let reports {
      reports.budget(1 + (style.width > 1 ? min(best.count, style.width) : 0))
      reports.rank(best, work: 1)
      if best.count > style.width { best.removeLast(best.count - style.width) }
    }
    return best
  }

  private func familiarPiece(in moves: [Placement], opening: Bool, random: inout RandomStream)
    -> Piece?
  {
    var available: UInt32 = 0
    for move in moves { available |= 1 << move.orientation.piece.rawValue }
    var selected: Piece?
    var bestPriority = -Double.infinity
    for piece in Piece.allCases where available & (1 << piece.rawValue) != 0 {
      let priority =
        piece.familiarity + random.gumbel() - (opening && piece.size < 3 ? 18 : 0)
      if priority > bestPriority {
        bestPriority = priority
        selected = piece
      }
    }
    return selected
  }

  private func distanceFromHome(_ placement: Placement, player: Player) -> Double {
    let move = placement.move
    let row = 2 * move.origin.row + move.orientation.height - 1
    let column = 2 * move.origin.column + move.orientation.width - 1
    return Double(abs(row - 2 * player.start.row) + abs(column - 2 * player.start.column)) / 2
  }
}

struct Choice: Sendable {
  let placement: Placement
  let priority: Double
}
