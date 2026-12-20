import KadoRules
import Synchronization
import Testing

@testable import KadoAI

private actor VisitCounter: SpatialEvaluator {
  let results: [Float]
  let halt: Int?
  private(set) var sizes = [Int]()

  init(_ board: Position, halt: Int? = nil) {
    var scores = [Float](repeating: 0, count: SpatialOutput.width)
    for (index, move) in board.placements().suffix(3).reversed().enumerated() {
      scores[SpatialPolicy.action(move, player: .blue)] = Float(96 - index * 20)
    }
    results = scores
    self.halt = halt
  }

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    if sizes.count == halt { throw SearchLimit.Expired() }
    sizes.append(inputs.count)
    return Array(repeating: results, count: inputs.count)
  }
}

struct DeepPlacementSearchTests {
  @Test func fourHalvingStagesUseTheExactChargedVisitsAndSeparateRoot() async throws {
    let board = Position()
    let counter = VisitCounter(board)
    let result = try await DeepPlacementSearch(network: counter).select(in: board, seed: 4096)
    var sizes = [1]
    for width in [16, 8, 4, 2] {
      sizes += Array(repeating: width, count: 1024 / width)
    }
    #expect(await counter.sizes == sizes)
    #expect(result.move == board.placements().last?.move)
    #expect(result.work == 4096)
    #expect(result.capped == false)
  }

  @Test func aLateBatchPreservesTheSameRankedMoveWithOrWithoutObservation() async throws {
    let board = Position()
    let leading = board.placements().suffix(3).reversed().map(\.move)
    let reports = Mutex<[ThinkingEvent]>([])
    let output = ThinkingReports(start: .now - .seconds(1)) { event in
      reports.withLock { $0.append(event) }
    }
    let first = DeepPlacementSearch(network: VisitCounter(board, halt: 7))
    let second = DeepPlacementSearch(network: VisitCounter(board, halt: 7))
    let observed = try await first.select(in: board, seed: 8, reports: output)
    output.finish(observed.move)
    let silent = try await second.select(in: board, seed: 8)
    #expect(observed.capped)
    #expect(observed.work == 96)
    #expect(silent.work == observed.work)
    #expect(observed.move == silent.move)
    #expect(observed.move == leading.first)
    let events = reports.withLock { $0 }
    guard case .snapshot(let initial) = events.first else {
      Issue.record("Expected the actual opening policy")
      return
    }
    #expect(initial.candidates.map(\.move) == leading)
    #expect(initial.progress == 1.0 / 4097.0)
    #expect(events.last == .decision(silent.move))
  }

  @Test func expiredAndCancelledDecisionsSkipInference() async throws {
    let board = Position()
    let counter = VisitCounter(board)
    let search = DeepPlacementSearch(network: counter)
    let expired = try await search.select(in: board, seed: 0, reports: nil, cap: .zero)
    #expect(expired.capped)
    #expect(expired.work == 0)
    #expect(board.isLegal(try #require(expired.move)))
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await search.select(in: board, seed: 0)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await counter.sizes.isEmpty)
  }

  @Test func forcedAndFinishedTurnsNeverSpendAVisit() async throws {
    var board = Position()
    let counter = VisitCounter(board)
    let search = DeepPlacementSearch(network: counter)
    var forced = 0
    while let move = board.legalMoves().first {
      if board.legalMoves().count == 1 {
        let result = try await search.select(in: board, seed: 11)
        #expect(result.move == move)
        #expect(result.work == 0)
        forced += 1
      }
      try board.play(move)
    }
    #expect(forced > 0)
    #expect(try await search.select(in: board, seed: 11).move == nil)
    #expect(await counter.sizes.isEmpty)
  }
}

private struct SearchRouteProbe: PositionEvaluator {
  let batchSize = 4
  let spatialEvaluator: (any SpatialEvaluator)?
  let splitSpatialEvaluator: (any SpatialEvaluator)?

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    throw Opponent.ModelUnavailable()
  }
}

extension DeepPlacementSearchTests {
  @Test func theNewProfileUsesOnlyTheSplitModelAndLeavesTheIncumbentOnItsOriginalRoute() async throws {
    let board = Position()
    let standard = VisitCounter(board)
    let split = VisitCounter(board)
    let network = SearchRouteProbe(spatialEvaluator: standard, splitSpatialEvaluator: split)
    try await InferenceSession.withSession(using: network, parallelism: 1) { service in
      let previous = NeuralOpponent(level: .placement(.standard), evaluator: service)
      let next = NeuralOpponent(level: .placement(.extended(opening: .leader)), evaluator: service)
      let incumbent = try await previous.chooseMove(in: board, seed: 12)
      #expect(incumbent == board.placements().last?.move)
      #expect(await standard.sizes.reduce(0, +) == 513)
      #expect(await split.sizes.isEmpty)
      let candidate = try await next.chooseMove(in: board, seed: 12)
      #expect(candidate == incumbent)
      #expect(await split.sizes.reduce(0, +) == 4097)
      #expect(await standard.sizes.reduce(0, +) == 513)
    }
  }

  @Test func calibrationRejectsAnInterruptedSplitSearchInsteadOfRecordingItAsFullStrength() async throws {
    let board = Position()
    let network = SearchRouteProbe(spatialEvaluator: nil, splitSpatialEvaluator: VisitCounter(board, halt: 1))
    let candidate = NeuralOpponent(level: .placement(.extended(opening: .leader)), evaluator: network)
    await Opponent.$offlineSkillCalibration.withValue(true) {
      await #expect(throws: SearchLimit.Expired.self) {
        try await candidate.chooseMove(in: board, seed: 27)
      }
    }
  }
}
