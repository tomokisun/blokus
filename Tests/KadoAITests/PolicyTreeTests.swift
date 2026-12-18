import Dispatch
import KadoRules
import Synchronization
import Testing

@testable import KadoAI

private final class EvaluationCounter: PositionEvaluator {
  let batchSize = 4
  private let count = Mutex(0)
  private let output = PositionEstimate(
    components: Array(repeating: 0, count: PositionEstimate.width))!
  var positions: Int { count.withLock { $0 } }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    try Task.checkCancellation()
    count.withLock { $0 += inputs.count }
    return Array(repeating: output, count: inputs.count)
  }
}

private struct DelayedNetwork: PositionEvaluator {
  let batchSize = 4
  let started: AsyncStream<Bool>.Continuation

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    started.yield(true)
    try await Task.sleep(for: .seconds(4))
    return []
  }
}

struct PolicyTreeTests {
  @Test func abandoningALongThinkCancelsAnOutstandingBatch() async throws {
    let (started, notice) = AsyncStream<Bool>.makeStream()
    defer { notice.finish() }
    let task = Task {
      try await DeepLevel.tree.chooseMove(
        in: Position(), seed: 192, evaluator: DelayedNetwork(started: notice))
    }
    var iterator = started.makeAsyncIterator()
    try #require(await iterator.next() == true)
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func anOverdueBatchKeepsTheLeadingLegalMoveBeforeTheSafetyLimit() async throws {
    let executor = DispatchQueue(label: "KadoAITests.PolicyTreeTests", qos: .userInitiated)
    try await withTaskExecutorPreference(executor) {
      let position = Position()
      let first = try #require(PolicyCandidate.ranked(in: position, for: .blue).first)
      let (_, notice) = AsyncStream<Bool>.makeStream()
      defer { notice.finish() }
      let start = ContinuousClock.now
      let move = try await DeepLevel.tree.select(
        in: position, seed: 71, evaluator: DelayedNetwork(started: notice),
        limit: SearchLimit(deadline: start + .milliseconds(400)))
      #expect(move == first.placement.move)
      #expect(start.duration(to: .now) < .seconds(1))
    }
  }

  @Test func aCompletedGameDoesNotConsultTheNetwork() async throws {
    var position = Position()
    while let move = position.legalMoves().first { try position.play(move) }
    let evaluator = EvaluationCounter()
    for tier in DeepLevel.allCases {
      let move = try await tier.chooseMove(in: position, seed: 32, evaluator: evaluator)
      #expect(move == nil)
    }
    #expect(evaluator.positions == 0)
  }

  #if !DEBUG
    @Test(arguments: DeepLevel.allCases)
    func observingTheTreePreservesEveryEvaluationAndTheBestMove(_ tier: DeepLevel) async throws {
      var position = Position()
      for ply in 0..<8 {
        let moves = position.legalMoves()
        try position.play(moves[(ply * 29 + 7) % moves.count])
      }
      try #require(position.legalMoves().count >= 24)
      let count: Int =
        switch tier {
        case .compactTree: 265
        case .tree: 401
        case .deepTree: 793
        case .guidedTree: 497
        case .doubledTree: 977
        }
      let network = EvaluationCounter()
      let limit = SearchLimit(deadline: nil)
      let baseline = try await tier.select(
        in: position, seed: 889, evaluator: network, limit: limit)
      #expect(network.positions == count)
      let observed = Mutex([ThinkingEvent]())
      let reports = ThinkingReports(start: .now - .seconds(1)) { event in
        observed.withLock { $0.append(event) }
      }
      let choice = try await tier.select(
        in: position, seed: 889, evaluator: network, limit: limit, reports: reports)
      reports.finish(choice)
      #expect(network.positions == count * 2)
      #expect(choice == baseline)
      #expect(position.isLegal(try #require(choice)))
      let events = observed.withLock { $0 }
      #expect(events.first?.progress ?? 1 < 1)
      #expect(events.last == .decision(choice))
      #expect(events.map(\.progress) == events.map(\.progress).sorted())
    }
  #endif
}
