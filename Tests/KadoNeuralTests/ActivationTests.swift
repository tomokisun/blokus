import KadoNeural
import KadoRules
import Testing

@testable import KadoAI

private actor OpeningProbe: PositionEvaluator, SpatialEvaluator {
  nonisolated var spatialEvaluator: (any SpatialEvaluator)? { self }
  private(set) var spatialInputs = 0
  private let logits: [Float]
  let batchSize = 4
  let piece: Piece
  private(set) var calls = 0

  nonisolated func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? { self }

  init(preferring piece: Piece) {
    self.piece = piece
    var scores = [Float](repeating: 0, count: SpatialOutput.width)
    for move in Position().placements() where move.orientation.piece == piece {
      scores[SpatialPolicy.action(move, player: .blue)] = 1_000
    }
    logits = scores
  }

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    spatialInputs += inputs.count
    return Array(repeating: logits, count: inputs.count)
  }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    calls += 1
    var signal = [Float](repeating: 0, count: PositionEstimate.width)
    signal[PolicyEncoding.pieceOffset + Int(piece.rawValue)] = 1_000
    return Array(repeating: PositionEstimate(components: signal)!, count: inputs.count)
  }
}

private struct FailingNetwork: PositionEvaluator, SpatialEvaluator {
  var spatialEvaluator: (any SpatialEvaluator)? { self }

  func predict(_ inputs: [PositionFeatures]) async throws -> [[Float]] {
    if cancellation { throw CancellationError() }
    throw NetworkError.invalidTensor
  }

  let batchSize = 4
  let cancellation: Bool

  func evaluator(for weights: PolicyWeights) -> (any PositionEvaluator)? { self }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    if cancellation { throw CancellationError() }
    throw NetworkError.invalidTensor
  }
}

@Suite(.serialized)
struct ActivationTests {
  @Test func earlierLevelsCanMoveBeforeSpatialWarmupAndBothSessionsLeaveTogether() async throws {
    let updates = AsyncStream<Int>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    try await withThrowingTaskGroup(of: Void.self) { tasks in
      tasks.addTask {
        defer { updates.continuation.finish() }
        try await KadoNetwork.prepareAndServe {
          updates.continuation.yield(1)
          for await _ in release.stream { break }
        } whenReady: {
          updates.continuation.yield(2)
        }
      }
      defer { tasks.cancelAll() }
      var iterator = updates.stream.makeAsyncIterator()
      try #require(await iterator.next() == 1)
      let policies = try #require(await LiveOpponents.shared.current)
      #expect(policies.spatialEvaluator == nil)
      let opening = Position()
      let player = Opponent(level: try #require(Level(rawValue: 26)))
      let reply = try await Opponent.$offlineSkillCalibration.withValue(true) {
        try await player.chooseMove(in: opening, seed: 721)
      }
      #expect(opening.isLegal(try #require(reply)))
      release.continuation.finish()
      try #require(await iterator.next() == 2)
      let complete = try #require(await LiveOpponents.shared.current)
      #expect(complete.splitSpatialEvaluator != nil)
      #expect(complete.spatialEvaluator != nil)
    }
    #expect(await LiveOpponents.shared.current == nil)
  }

  @Test func theLaunchTaskServesEveryNeuralLevelAndUnregistersOnCancellation() async throws {
    let network = try await KadoNetwork.prewarm()
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { try await network.serveUntilCancelled() }
      defer { group.cancelAll() }
      let deadline = ContinuousClock.now + .seconds(3)
      while await LiveOpponents.shared.current == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(1))
      }
      try #require(await LiveOpponents.shared.current != nil)
      let opening = Position()
      for level in Level.allCases where level > .strongestSearch {
        let move = try await Opponent(level: level).chooseMove(in: opening, seed: 361)
        #expect(opening.isLegal(try #require(move)))
      }
    }
    #expect(await LiveOpponents.shared.current == nil)
  }

  @Test(arguments: [28, 29, 30])
  func inferenceErrorsFallBackToSearchButCancellationStillThrows(number: Int) async throws {
    let opening = Position()
    let reference = try await Opponent(level: .strongestSearch).chooseMove(in: opening, seed: 501)
    let opponent = Opponent(level: try #require(Level(rawValue: number)))
    for cancelled in [false, true] {
      let network = FailingNetwork(cancellation: cancelled)
      try await InferenceSession.withSession(using: network, parallelism: 1) { session in
        try await LiveOpponents.shared.withSession(session) {
          if cancelled {
            await #expect(throws: CancellationError.self) {
              try await opponent.chooseMove(in: opening, seed: 501)
            }
          } else {
            let move = try await opponent.chooseMove(in: opening, seed: 501)
            #expect(move == reference)
          }
        }
      }
    }
  }

  @Test func onlyThePromotedLevelsUseTheLiveModelAndRevertWhenItStops() async throws {
    let levels = Level.allCases.filter { $0 > .strongestSearch }
    try #require(levels.count == Level.strongest.rawValue - Level.strongestSearch.rawValue)
    let position = Position()
    let fallback = Opponent(level: .strongestSearch)
    let before = try #require(try await fallback.chooseMove(in: position, seed: 204))
    let alternative = try #require(
      PolicyCandidate.ranked(in: position, for: .blue).prefix(32).first {
        $0.placement.orientation.piece != before.piece
      })
    let piece = alternative.placement.orientation.piece
    let probe = OpeningProbe(preferring: piece)
    try await InferenceSession.withSession(using: probe, parallelism: 1) { service in
      try await LiveOpponents.shared.withSession(service) {
        for level in levels {
          let selected = try await Opponent(level: level).chooseMove(in: position, seed: 204)
          #expect(selected?.piece == piece)
        }
        #expect(try await fallback.chooseMove(in: position, seed: 204) == before)
      }
    }
    #expect(await probe.calls == 4)
    #expect(await probe.spatialInputs == 513 + 4097)
    for level in levels {
      let after = try await Opponent(level: level).chooseMove(in: position, seed: 204)
      #expect(after == before)
    }
  }
}
