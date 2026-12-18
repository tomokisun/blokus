import KadoRules
import Testing

@testable import KadoAI

struct FeatureTests {
  @Test func boundedPriorsMatchTheStableFullRankingThroughAnEntireGame() throws {
    var board = Position()
    var ply = 0
    while let player = board.turn {
      let all = PolicyCandidate.ranked(in: board, for: player)
      for width in [1, 16, 32] {
        let top = PolicyCandidate.ranked(in: board, for: player, limit: width)
        #expect(top.map(\.placement.move) == all.prefix(width).map(\.placement.move))
        #expect(top.map(\.prior) == all.prefix(width).map(\.prior))
      }
      try board.play(all[(ply * 133 + 5) % all.count].placement.move)
      ply += 1
    }
  }

  @Test(arguments: Player.allCases)
  func theMoverAlwaysStartsAtBottomLeftWithClockwiseRelativeSeats(_ player: Player) {
    let perspective = BoardPerspective(player)
    let start = PositionFeatures(Position(), perspective: perspective)
    for (offset, expected) in [380, 0, 19, 399].enumerated() {
      let corner = perspective.seat(offset).start
      #expect(perspective.index(of: corner) == expected)
      #expect(start.cells[expected] & (1 << (offset + 4)) != 0)
      let context = offset * PositionFeatures.seatWidth
      #expect(start.context[context..<(context + 21)].allSatisfy { $0 == 1 })
      #expect(start.context[context + 42] == 0)
      #expect(start.context[context + 50] == 0)
    }
    let all = (0..<400).map { perspective.index(of: Cell(row: $0 / 20, column: $0 % 20)) }
    #expect(Set(all) == Set(0..<400))
  }

  @Test func movingChangesOccupancyForbiddenSquaresAndTheRightInventory() throws {
    var position = Position()
    let blue = try #require(position.legalMoves().first { $0.piece == .monomino })
    try position.play(blue)
    let perspective = BoardPerspective(.yellow)
    let features = PositionFeatures(position, perspective: perspective)
    let previous = 3 * PositionFeatures.seatWidth
    let filled = features.cells[perspective.index(of: .init(row: 19, column: 0))]
    let beside = features.cells[perspective.index(of: .init(row: 18, column: 0))]
    #expect(filled & 15 == 8)
    #expect((filled >> 8) & 15 == 15)
    #expect((beside >> 8) & 15 == 8)
    #expect(features.context[0] == 1)
    #expect(features.context[previous] == 0)
    #expect(features.context[previous + 42] == Float(1) / 21)
    #expect(features.context[50] == Float(1) / 84)
  }

  @Test func eachLegalMoveUsesDistinctFootprintEntriesAndOnePieceLogit() throws {
    var position = Position()
    for ply in 0..<24 {
      let player = try #require(position.turn)
      let policy = PolicyEncoding(position, for: player)
      let placements = position.placements()
      for placement in placements {
        let indices = policy.indices(for: placement)
        let piece = Int(placement.orientation.piece.rawValue)
        if indices.count > PolicyEncoding.maxIndices || indices.count != Set(indices).count
          || indices.last != UInt16(PolicyEncoding.pieceOffset + piece)
          || indices.dropLast().contains(where: { $0 >= PolicyEncoding.pieceOffset })
        {
          Issue.record("Invalid footprint at ply \(ply)")
          return
        }
      }
      try position.play(placements[(ply * 17 + 3) % placements.count].move)
    }
  }

  @Test func defendingAvoidsEdgesThatWouldBlockLikelyFutureSquares() throws {
    let own = PolicyEncoding.size + 4
    var components = [Float](repeating: 0, count: PositionEstimate.width)
    components[own + 1] = 1
    components[own + 400 + 2] = 1
    let estimate = try #require(PositionEstimate(components: components))
    let denied = estimate.priorityAdjustment(for: [0, 402], level: .defend, scale: 1)
    let blocked = estimate.priorityAdjustment(for: [0, 401], level: .defend, scale: 1)
    #expect(denied > blocked)
    #expect(estimate.priorityAdjustment(for: [1], level: .capture, scale: 1) == 1.5)
    #expect(estimate.priorityAdjustment(for: [2], level: .defend, scale: 1) == 0)
  }

  @Test func predictionsRejectInvalidDataAndMapRelativeMarginsBackToRealSeats() throws {
    var components = [Float](repeating: 0, count: PositionEstimate.width)
    #expect(PositionEstimate(components: []) == nil)
    components[0] = .nan
    #expect(PositionEstimate(components: components) == nil)
    components[0] = 0
    for index in 0..<4 { components[PolicyEncoding.size + index] = Float(index) / 4 }
    let estimate = try #require(PositionEstimate(components: components))
    #expect(estimate.margin(for: .red, relativeTo: .red) == 0)
    #expect(estimate.margin(for: .green, relativeTo: .red) == 3)
    #expect(estimate.margin(for: .blue, relativeTo: .red) == 6)
    #expect(estimate.margin(for: .yellow, relativeTo: .red) == 9)
  }
}
