import Foundation
import KadoRules
import Testing

@testable import KadoAI
@testable import KadoNeural

private struct SpatialReference: Sendable {
  let inputs: [PositionFeatures]
  let expected: [[Float]]

  init() throws {
    let file = try #require(Bundle.module.url(forResource: "KadoSpatial", withExtension: "ref"))
    let data = try Data(contentsOf: file)
    let n = 16
    let area = PositionFeatures.area
    let context = PositionFeatures.contextSize
    let width = SpatialOutput.width
    try #require(data.count == n * (area + context + width) * 4)
    inputs = try data.withUnsafeBytes { bytes in
      try (0..<n).map { row in
        let cells = (0..<area).map {
          bytes.loadUnaligned(fromByteOffset: (row * area + $0) * 4, as: UInt32.self)
        }
        let values = (0..<context).map {
          bytes.loadUnaligned(fromByteOffset: (n * area + row * context + $0) * 4, as: Float.self)
        }
        return try #require(PositionFeatures(cells: cells, context: values))
      }
    }
    expected = data.withUnsafeBytes { bytes in
      (0..<n).map { row in
        let start = n * (area + context) + row * width
        return (0..<width).map {
          bytes.loadUnaligned(fromByteOffset: (start + $0) * 4, as: Float.self)
        }
      }
    }
  }

  func check(_ evaluator: any SpatialEvaluator, offset: Int = 0) async throws {
    try #require(evaluator.batchCounts == [1, 2, 4, 8, 16])
    for count in evaluator.batchCounts + [3, 17] {
      let indices = (0..<count).map { ($0 + offset) % inputs.count }
      let predictions = try await evaluator.predict(indices.map { inputs[$0] })
      try #require(predictions.count == count)
      var maximum: Float = 0
      for (index, vector) in zip(indices, predictions) {
        try #require(vector.count == SpatialOutput.width)
        for (actual, reference) in zip(vector, expected[index]) {
          let difference = abs(actual - reference)
          maximum = difference.isFinite ? max(maximum, difference) : .infinity
        }
      }
      #expect(maximum < 0.002)
    }
  }
}

struct SpatialNetworkTests {
  @Test func aMissingSpatialGraphLeavesBothEstablishedModelsAvailable() async throws {
    let network = try await KadoNetwork.prewarm(cpuOnly: false, parallelism: 1) {
      throw NetworkError.assetMissing
    }
    #expect(network.spatialEvaluator == nil)
    #expect(network.splitSpatialEvaluator == nil)
    for weights in PolicyWeights.allCases {
      let evaluator = try #require(network.evaluator(for: weights))
      let features = PositionFeatures(Position(), perspective: BoardPerspective(.blue))
      #expect(try await evaluator.evaluate([features]).count == 1)
    }
  }

  @Test func cancelledPreparationNeverRegistersAPartialNetwork() async throws {
    await #expect(throws: CancellationError.self) {
      try await KadoNetwork.prewarm(cpuOnly: false, parallelism: 1) {
        throw CancellationError()
      }
    }
  }

  @Test(arguments: [true, false])
  func splitBatchesStillMatchTheFrozenTorchOutputs(cpuOnly: Bool) async throws {
    let network = try await KadoNetwork.prewarm(cpuOnly: cpuOnly)
    let split = try #require(network.splitSpatialEvaluator)
    try await SpatialReference().check(split)
  }

  #if os(macOS)
    @Test func theAccelerateMirrorSupportsTheSameFourLaneSchedule() async throws {
      let lanes = try (0..<4).map { _ in try SpatialMirror(asset: KadoNetwork.spatialAsset()) }
      let split = try SplitSpatialInference(cpu: lanes, wide: nil)
      try await SpatialReference().check(split)
    }
  #endif

  @Test func overlappingDecisionsNeverReadAnotherGamesSpatialPrediction() async throws {
    let network = try await KadoNetwork.prewarm(cpuOnly: false, parallelism: 2)
    let model = try #require(network.spatialEvaluator)
    let reference = try SpatialReference()
    try await withThrowingTaskGroup(of: Void.self) { group in
      for offset in [0, 5, 9, 12] {
        group.addTask { try await reference.check(model, offset: offset) }
      }
      try await group.waitForAll()
    }
  }

  @Test(arguments: [true, false])
  func theBundledNetworkMatchesEveryTorchHeadAtAllBatchSizes(cpu: Bool) async throws {
    let network = try await KadoNetwork.prewarm(cpuOnly: cpu)
    let model = try #require(network.spatialEvaluator)
    try await SpatialReference().check(model)
  }

  #if os(macOS)
    @Test func accelerateReadsTheSameTensorsAndPreservesPaddedBatchOrder() async throws {
      let mirror = try SpatialMirror(asset: KadoNetwork.spatialAsset())
      try await SpatialReference().check(mirror)
    }
  #endif
}

extension ActivationTests {
  private struct RecordedDecisions: Decodable {
    struct Answer: Decodable {
      let ply: Int
      let move: Move
    }
    let record: GameRecord
    let seed: UInt64
    let expected: [Answer]
  }

  @Test func theInstalledLevelRepeatsItsFrozenDecisionsFromOpeningToPasses() async throws {
    let file = try #require(
      Bundle.module.url(forResource: "SpatialDecisions", withExtension: "json"))
    let sample = try JSONDecoder().decode(RecordedDecisions.self, from: Data(contentsOf: file))
    let actor = Opponent(level: try #require(Level(rawValue: 29)))
    let network = try await KadoNetwork.prewarm()
    try await network.withOpponents(parallelism: 1) {
      try await Opponent.$offlineSkillCalibration.withValue(true) {
        var stream = RandomStream(seed: sample.seed)
        var board = Position()
        let checks = Dictionary(uniqueKeysWithValues: sample.expected.map { ($0.ply, $0.move) })
        for (index, move) in sample.record.moves.enumerated() {
          let seed = stream.next()
          if let recorded = checks[index] {
            let start = ContinuousClock.now
            let chosen = try #require(try await actor.chooseMove(in: board, seed: seed))
            let elapsed = start.duration(to: .now)
            #expect(chosen == recorded)
            #expect(board.isLegal(chosen))
            #if !DEBUG
              #expect(elapsed * 4 <= .seconds(10))
            #endif
          }
          try board.play(move)
        }
        #expect(board.isFinished)
        #expect(try await actor.chooseMove(in: board, seed: stream.next()) == nil)
      }
    }
  }
}
