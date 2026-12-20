import Foundation
import KadoRules
import Testing

@testable import KadoAI
@testable import KadoNeural

private struct DeepDecision: Decodable {
  let game: Int
  let seat: Int
  let moves: [Move]
  let seed: UInt64
  let expected: Move

  static func read() throws -> [Self] {
    let file = try #require(Bundle.module.url(forResource: "DeepDecisions", withExtension: "json"))
    let fixtures = try JSONDecoder().decode([Self].self, from: Data(contentsOf: file))
    try #require(fixtures.map(\.seat) == [0, 1, 2, 3])
    return fixtures
  }

  func position() throws -> Position {
    var board = Position()
    for move in moves { try board.play(move) }
    try #require(board.turn?.rawValue == seat)
    try #require(board.isLegal(expected))
    try #require(board.placements().count > 1)
    return board
  }
}

extension ActivationTests {
  @Test func theFourLaneSearchMatchesAReal4096VisitDecisionFromEachColour() async throws {
    let fixtures = try DeepDecision.read()
    let network = try await KadoNetwork.prewarm()
    try await InferenceSession.withSession(using: network, parallelism: 1) { session in
      let model = try #require(session.splitSpatialEvaluator)
      let search = DeepPlacementSearch(network: model)
      for sample in fixtures {
        let position = try sample.position()
        let start = ContinuousClock.now
        let result = try await search.select(in: position, seed: sample.seed)
        let elapsed = start.duration(to: .now)
        #expect(result.capped == false)
        #expect(result.work == 4096)
        #expect(result.move == sample.expected, "Game \(sample.game)")
        #expect(elapsed < .seconds(10))
      }
    }
  }

  #if os(macOS) && !DEBUG
    @Test func theAccelerateRoutePreservesTheFourFrozenDeepChoices() async throws {
      let lanes = try (0..<4).map { _ in try SpatialMirror(asset: KadoNetwork.spatialAsset()) }
      let split = try SplitSpatialInference(cpu: lanes, wide: nil)
      let search = DeepPlacementSearch(network: split)
      for sample in try DeepDecision.read() {
        let position = try sample.position()
        let result = try await search.select(in: position, seed: sample.seed)
        #expect(result.capped == false)
        #expect(result.work == 4096)
        #expect(result.move == sample.expected, "Game \(sample.game)")
      }
    }
  #endif
}

#if !DEBUG
  extension ActivationTests {
    @Test func theOptionalDrawChangesTheOpeningAfterExactlyTheSameSearch() async throws {
      var board = Position()
      try board.play(Move(orientation: Piece.w5.orientations[1], origin: Cell(row: 17, column: 0)))
      let position = board
      let seed: UInt64 = 16_330_809_475_241_700_166
      let network = try await KadoNetwork.prewarm()
      let model = try #require(network.splitSpatialEvaluator)
      let normal = DeepPlacementSearch(network: model)
      let varied = DeepPlacementSearch(network: model, profile: .extended(opening: .d2))
      let result = try await normal.select(in: position, seed: seed)
      let alternate = try await varied.select(in: position, seed: seed)
      #expect(result.work == 4096)
      #expect(alternate.work == result.work)
      #expect(!result.capped && !alternate.capped)
      let origin = Cell(row: 0, column: 0)
      #expect(result.move == Move(orientation: Piece.w5.orientations[2], origin: origin))
      #expect(alternate.move == Move(orientation: Piece.v5.initialOrientation, origin: origin))
    }
  }
#endif
