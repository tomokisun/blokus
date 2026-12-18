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

  @Test func theOpeningBookOnlyRecommendsPlayableMovesFromTheObservedOpening() throws {
    var position = Position()
    #expect(OpeningBook.select(in: position, for: .blue, reports: nil) == nil)
    for _ in 0..<4 {
      try position.play(try #require(position.legalMoves().first { $0.piece == .w5 }))
    }
    for _ in 0..<8 {
      let mover = try #require(position.turn)
      let move = try #require(OpeningBook.select(in: position, for: mover, reports: nil))
      try position.play(move)
    }
    #expect(OpeningBook.select(in: position, for: .blue, reports: nil) == nil)
  }

  #if !DEBUG
    @Test func observingTheTreePreservesEveryEvaluationAndTheBestMove() async throws {
      var position = Position()
      for ply in 0..<8 {
        let moves = position.legalMoves()
        try position.play(moves[(ply * 29 + 7) % moves.count])
      }
      try #require(position.legalMoves().count >= 16)
      let network = EvaluationCounter()
      let limit = SearchLimit(deadline: nil)
      let baseline = try await DeepLevel.tree.select(
        in: position, seed: 889, evaluator: network, limit: limit)
      #expect(network.positions == 401)
      let observed = Mutex([ThinkingEvent]())
      let reports = ThinkingReports(start: .now - .seconds(1)) { event in
        observed.withLock { $0.append(event) }
      }
      let choice = try await DeepLevel.tree.select(
        in: position, seed: 889, evaluator: network, limit: limit, reports: reports)
      reports.finish(choice)
      #expect(network.positions == 802)
      #expect(choice == baseline)
      #expect(position.isLegal(try #require(choice)))
      let events = observed.withLock { $0 }
      #expect(events.first?.progress ?? 1 < 1)
      #expect(events.last == .decision(choice))
      #expect(events.map(\.progress) == events.map(\.progress).sorted())
    }
  #endif
}
