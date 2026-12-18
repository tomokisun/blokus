import KadoAI
import KadoRules

public enum DecisionFailure: String, Codable, Error, Sendable {
  case timeout
  case analysisError
  case verificationMismatch
  case legacyUnknown
}

public struct HumanDecision: Sendable {
  public let index: Int
  public let before: Position
  public let move: Move

  func accepts(_ result: MoveAnalysis) -> Bool {
    result.player == before.turn && result.piecesPlaced == index && result.move == move
      && result.analyserID == GamePerformance.analyserID
      && result.legalMoveCount == before.legalMoves().count
      && (0...1).contains(result.rankPercentile)
      && result.normalizedLoss.isFinite && result.normalizedLoss >= 0
      && result.forecastPercentile.map { (0...1).contains($0) } != false
      && result.development.map {
        (0...1).contains($0.rankPercentile) && $0.normalizedLoss.isFinite
          && $0.normalizedLoss >= 0
      } != false
  }

  @concurrent
  public func evaluate(
    using analyser: MoveAnalyser,
    until deadline: ContinuousClock.Instant = .now + .milliseconds(250)
  ) async throws -> Result<MoveAnalysis, DecisionFailure> {
    do {
      let result = try await analyser.analyze(move, in: before, until: deadline)
      try Task.checkCancellation()
      return .success(result)
    } catch MoveAnalysis.AnalysisError.deadlineExceeded {
      try Task.checkCancellation()
      return .failure(.timeout)
    } catch {
      try Task.checkCancellation()
      return .failure(.analysisError)
    }
  }
}

public struct DecisionHistory: Sendable {
  public static let settlementBudget = Duration.milliseconds(1500)
  public private(set) var pending: [HumanDecision] = []
  public private(set) var completed: [MoveAnalysis] = []
  public private(set) var failures: [Int: DecisionFailure] = [:]
  public private(set) var recoveredTimeouts = Set<Int>()
  private var timedOut: [HumanDecision] = []

  public let human: Player

  public init(human: Player = .blue) {
    self.human = human
  }

  public var hasTimeouts: Bool { !timedOut.isEmpty }

  @discardableResult
  public mutating func remember(_ move: Move, before: Position) -> HumanDecision {
    precondition(before.turn == human)
    let index = Piece.allCases.count - before[human].inventory.piecesLeft
    let item = HumanDecision(index: index, before: before, move: move)
    pending.append(item)
    return item
  }

  public mutating func resolve(_ index: Int, result: Result<MoveAnalysis, DecisionFailure>) {
    guard let offset = pending.firstIndex(where: { $0.index == index }) else { return }
    record(pending.remove(at: offset), result: result)
  }

  private mutating func record(
    _ decision: HumanDecision, result: Result<MoveAnalysis, DecisionFailure>
  ) {
    let index = decision.index
    switch result {
    case .success(let analysis) where decision.accepts(analysis):
      completed.append(analysis)
      if failures.removeValue(forKey: index) == .timeout {
        recoveredTimeouts.insert(index)
      }
    case .success:
      failures[index] = .verificationMismatch
    case .failure(let issue):
      failures[index] = issue
      if issue == .timeout { timedOut.append(decision) }
    }
  }

  public mutating func restore(
    _ results: [MoveAnalysis], failures: [Int: DecisionFailure], recovered: Set<Int>
  ) {
    for result in results { resolve(result.piecesPlaced, result: .success(result)) }
    for decision in pending {
      if let issue = failures[decision.index] {
        resolve(decision.index, result: .failure(issue))
      }
    }
    recoveredTimeouts = recovered.intersection(completed.map(\.piecesPlaced))
  }

  @concurrent
  public func settling(
    using analyser: MoveAnalyser, budget: Duration = settlementBudget,
    includePending: Bool = true
  ) async throws -> Self {
    let end = ContinuousClock.now + budget
    var history = self
    for item in pending where includePending {
      try Task.checkCancellation()
      let deadline = min(end, .now + .milliseconds(250))
      let result = try await item.boundedEvaluation(using: analyser, until: deadline)
      history.resolve(item.index, result: result)
    }
    let retries = history.timedOut
    let recovered = try await history.retryTimeouts(using: analyser, until: end)
    try Task.checkCancellation()
    history.timedOut.removeAll()
    for (item, result) in zip(retries, recovered) {
      history.record(item, result: result)
    }
    return history
  }

  private typealias Outcome = Result<MoveAnalysis, DecisionFailure>

  private func retryTimeouts(
    using analyser: MoveAnalyser, until end: ContinuousClock.Instant
  ) async throws -> [Outcome] {
    guard !timedOut.isEmpty else { return [] }
    return try await withThrowingTaskGroup(of: (Int, Outcome).self) { group in
      var ordered = Array(repeating: Outcome.failure(.timeout), count: timedOut.count)
      for (index, item) in timedOut.enumerated() {
        if index >= 2, let (slot, result) = try await group.next() {
          ordered[slot] = result
        }
        try Task.checkCancellation()
        guard .now < end else { break }
        group.addTask { (index, try await item.boundedEvaluation(using: analyser, until: end)) }
      }
      for try await (slot, result) in group { ordered[slot] = result }
      return ordered
    }
  }
}

extension HumanDecision {
  fileprivate func boundedEvaluation(
    using analyser: MoveAnalyser, until deadline: ContinuousClock.Instant
  ) async throws -> Result<MoveAnalysis, DecisionFailure> {
    guard ContinuousClock.now < deadline else { return .failure(.timeout) }
    return try await withThrowingTaskGroup(of: Result<MoveAnalysis, DecisionFailure>.self) {
      group in
      group.addTask { try await evaluate(using: analyser, until: deadline) }
      group.addTask {
        try await Task.sleep(until: deadline, clock: .continuous)
        return .failure(.timeout)
      }
      defer { group.cancelAll() }
      return try await group.next() ?? .failure(.timeout)
    }
  }
}
