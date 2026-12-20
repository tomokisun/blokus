import AICore
import Domain
import Foundation
import Testing

extension AppBaseSuite {
  // MARK: - Board geometry

  @Test
  func trigonBoardIsHexagonOfTriangles() {
    let board = BoardGeometry.trigon
    #expect(board.width == 35)
    #expect(board.height == 18)
    #expect(board.playableCellCount == 486)
    #expect(BoardGeometry.trigonThreePlayer.playableCellCount == 384)
    #expect(BoardGeometry.classic.playableCellCount == 400)

    // Top row spans x 8...26, the widest rows span the whole width.
    #expect(board.contains(BoardPoint(x: 8, y: 0)))
    #expect(board.contains(BoardPoint(x: 26, y: 0)))
    #expect(!board.contains(BoardPoint(x: 7, y: 0)))
    #expect(!board.contains(BoardPoint(x: 27, y: 0)))
    #expect(board.contains(BoardPoint(x: 0, y: 8)))
    #expect(board.contains(BoardPoint(x: 34, y: 9)))
    #expect(board.contains(BoardPoint(x: 8, y: 17)))
    #expect(!board.contains(BoardPoint(x: 7, y: 17)))
    #expect(!board.contains(BoardPoint(x: -1, y: 8)))

    // The three-player board drops the outer ring.
    #expect(!BoardGeometry.trigonThreePlayer.contains(BoardPoint(x: 17, y: 0)))
    #expect(!BoardGeometry.trigonThreePlayer.contains(BoardPoint(x: 0, y: 8)))
    #expect(BoardGeometry.trigonThreePlayer.contains(BoardPoint(x: 2, y: 8)))

    #expect(board.cellShape(at: BoardPoint(x: 8, y: 0)) == .triangleUp)
    #expect(board.cellShape(at: BoardPoint(x: 9, y: 0)) == .triangleDown)
    #expect(BoardGeometry.classic.cellShape(at: BoardPoint(x: 3, y: 3)) == .square)
  }

  @Test
  func trigonInteriorTriangleHasThreeEdgeAndNineCornerNeighbors() {
    let board = BoardGeometry.trigon
    let up = board.index(of: BoardPoint(x: 16, y: 4))
    let down = board.index(of: BoardPoint(x: 17, y: 4))
    #expect(board.cellShape(at: BoardPoint(x: 16, y: 4)) == .triangleUp)
    #expect(Set(board.edgeNeighbors(of: up).map(board.point(at:))) == [
      BoardPoint(x: 15, y: 4), BoardPoint(x: 17, y: 4), BoardPoint(x: 16, y: 5),
    ])
    #expect(Set(board.edgeNeighbors(of: down).map(board.point(at:))) == [
      BoardPoint(x: 16, y: 4), BoardPoint(x: 18, y: 4), BoardPoint(x: 17, y: 3),
    ])
    #expect(board.cornerNeighbors(of: up).count == 9)
    #expect(board.cornerNeighbors(of: down).count == 9)

    // A corner of the hexagon has fewer neighbours.
    let corner = board.index(of: BoardPoint(x: 8, y: 0))
    #expect(board.edgeNeighbors(of: corner).count == 2)
  }

  @Test
  func boardNeighborTablesAreSymmetricAndDisjoint() {
    for geometry in [BoardGeometry.classic, .trigon, .trigonThreePlayer] {
      for index in 0..<geometry.cellCount where geometry.isPlayable(index: index) {
        let edges = Set(geometry.edgeNeighbors(of: index))
        let corners = Set(geometry.cornerNeighbors(of: index))
        #expect(edges.isDisjoint(with: corners))
        #expect(!edges.contains(index) && !corners.contains(index))
        for neighbor in edges {
          #expect(geometry.isPlayable(index: neighbor))
          #expect(geometry.edgeNeighbors(of: neighbor).contains(index))
        }
        for neighbor in corners {
          #expect(geometry.cornerNeighbors(of: neighbor).contains(index))
        }
      }
    }
  }

  @Test
  func trigonStartingPointsAreSixDistinctCellsOnEveryBoard() {
    let starts = BoardGeometry.trigon.sharedStartingPoints
    #expect(starts.count == 6)
    #expect(Set(starts).count == 6)
    for start in starts {
      #expect(BoardGeometry.trigon.contains(start))
      #expect(BoardGeometry.trigonThreePlayer.contains(start))
    }
    #expect(BoardGeometry.classic.sharedStartingPoints.isEmpty)
  }

  // MARK: - Pieces

  @Test
  func trigonPieceSetIsTheTwentyTwoFreePolyiamonds() {
    let pieces = PieceLibrary.trigonPieces
    #expect(pieces.count == 22)
    #expect(pieces.allSatisfy { $0.edition == .trigon })
    #expect(PieceLibrary.pieces.allSatisfy { $0.edition == .classic })
    #expect(PieceLibrary.pieces(for: .trigon) == pieces)
    #expect(Set(PieceLibrary.allPieces.map(\.id)).count == PieceLibrary.allPieces.count)

    let sizes = Dictionary(grouping: pieces, by: \.baseCells.count).mapValues(\.count)
    #expect(sizes == [1: 1, 2: 1, 3: 1, 4: 3, 5: 4, 6: 12])
    #expect(pieces.reduce(0) { $0 + $1.baseCells.count } == 110)

    // Fixed polyiamond counts (OEIS A001367): 2, 3, 6, 14, 36, 94.
    let orientationsBySize = Dictionary(grouping: pieces, by: \.baseCells.count)
      .mapValues { $0.reduce(0) { $0 + $1.variants.count } }
    #expect(orientationsBySize == [1: 2, 2: 3, 3: 6, 4: 14, 5: 36, 6: 94])

    // No orientation is shared by two pieces, so every piece is a different shape.
    var owners: [[BoardPoint]: String] = [:]
    for piece in pieces {
      for variant in piece.variants {
        #expect(owners[variant] == nil)
        owners[variant] = piece.id
      }
    }
  }

  @Test
  func trigonPieceOrientationsStayConnectedTriangles() {
    let geometry = BoardGeometry.trigon
    for piece in PieceLibrary.trigonPieces {
      let baseUp = piece.baseCells.filter(BoardGeometry.isUpTriangle).count
      let baseCounts = Set([baseUp, piece.baseCells.count - baseUp])
      for variant in piece.variants {
        #expect(variant.count == piece.baseCells.count)
        #expect(variant.map(\.y).min() == 0)
        #expect([0, 1].contains(variant.map(\.x).min()))

        // Rotating by 60° swaps up and down triangles, so only the pair of counts is preserved.
        let up = variant.filter(BoardGeometry.isUpTriangle).count
        #expect(Set([up, variant.count - up]) == baseCounts)

        // Placed in the middle of the board, the cells form one edge-connected group.
        let origin = BoardPoint(x: 16, y: 6)
        let cells = Set(variant.map { geometry.index(of: BoardPoint(x: $0.x + origin.x, y: $0.y + origin.y)) })
        var reached: Set<Int> = [cells.first!]
        var queue = [cells.first!]
        while let next = queue.popLast() {
          for neighbor in geometry.edgeNeighbors(of: next) where cells.contains(neighbor) && reached.insert(neighbor).inserted {
            queue.append(neighbor)
          }
        }
        #expect(reached == cells)
      }
    }
  }

  @Test
  func trigonRotationCyclesThroughSixOrientations() throws {
    let asymmetric = try #require(PieceLibrary.trigonPieces.first { $0.variants.count == 12 })
    var index = 0
    var visited: [Int] = []
    for _ in 0..<6 {
      visited.append(index)
      index = try #require(asymmetric.rotatedVariantIndex(from: index))
    }
    #expect(index == 0)
    #expect(Set(visited).count == 6)

    let flipped = try #require(asymmetric.flippedVariantIndex(from: 0))
    #expect(flipped != 0)
    #expect(asymmetric.flippedVariantIndex(from: flipped) == 0)

    let hexagon = try #require(PieceLibrary.pieceById["trigon-6a"])
    #expect(hexagon.variants.count == 1)
    #expect(hexagon.rotatedVariantIndex(from: 0) == 0)

    // Classic rotation keeps its 90° steps.
    let classicL = try #require(PieceLibrary.pieceById["penta-L-5"])
    #expect(classicL.rotatedVariantIndex(from: 0) == 2)
    #expect(classicL.flippedVariantIndex(from: 0) == 1)
  }

  // MARK: - Rules

  @Test
  func trigonGameStartsWithTrigonPiecesOnHexBoard() {
    let state = GameState(gameId: "TRIGON", players: [.blue, .yellow, .red, .green], authorityId: .blue, edition: .trigon)
    #expect(state.edition == .trigon)
    #expect(state.geometry.playableCellCount == 486)
    #expect(state.board.rawCells.count == 35 * 18)
    #expect(state.board.width == 35)
    #expect(state.remainingPieces[.green] == Set(PieceLibrary.trigonPieces.map(\.id)))
    #expect(state.startingPoints(for: .blue) == BoardGeometry.trigon.sharedStartingPoints)
    #expect(state.hasAnyLegalMove(for: .blue))

    let threePlayer = GameState(gameId: "TRIGON-3", players: [.blue, .yellow, .red], authorityId: .blue, edition: .trigon)
    #expect(threePlayer.geometry.playableCellCount == 384)

    let classic = GameState(gameId: "CLASSIC", players: [.blue, .yellow], authorityId: .blue)
    #expect(classic.edition == .classic)
    #expect(classic.geometry.playableCellCount == 400)
  }

  @Test
  func trigonFirstPieceMustCoverAFreeStartingPoint() {
    var state = GameState(gameId: "TRIGON", players: [.blue, .yellow], authorityId: .blue, edition: .trigon)
    let upTriangle = 0  // trigon-1 variant 0 is [(0, 0)], an up triangle at an even origin.
    let downTriangle = 1  // variant 1 is [(1, 0)], a down triangle right of an even origin.
    #expect(PieceLibrary.pieceById["trigon-1"]?.variants == [[BoardPoint(x: 0, y: 0)], [BoardPoint(x: 1, y: 0)]])

    // Not on a starting point.
    #expect(!state.canPlace(pieceId: "trigon-1", variantId: upTriangle, origin: BoardPoint(x: 17, y: 5), playerId: .blue))
    // Odd origin would turn the triangle upside down.
    #expect(!state.canPlace(pieceId: "trigon-1", variantId: upTriangle, origin: BoardPoint(x: 18, y: 3), playerId: .blue))
    // Classic pieces are not part of a Trigon game.
    #expect(!state.canPlace(pieceId: "mono-1", variantId: 0, origin: BoardPoint(x: 17, y: 3), playerId: .blue))

    #expect(state.apply(action: .place(pieceId: "trigon-1", variantId: upTriangle, origin: BoardPoint(x: 17, y: 3)), by: .blue) == nil)
    #expect(state.board[BoardPoint(x: 17, y: 3)] == .blue)

    // The covered starting point is no longer available to anyone else.
    #expect(!state.startingPoints(for: .yellow).contains(BoardPoint(x: 17, y: 3)))
    #expect(state.startingPoints(for: .yellow).count == 5)
    #expect(state.apply(action: .place(pieceId: "trigon-1", variantId: downTriangle, origin: BoardPoint(x: 24, y: 6)), by: .yellow) == nil)
    #expect(state.board[BoardPoint(x: 25, y: 6)] == .yellow)
  }

  @Test
  func trigonPiecesOfOneColorTouchOnlyAtCorners() {
    var state = GameState(gameId: "TRIGON", players: [.blue, .yellow], authorityId: .blue, edition: .trigon)
    #expect(state.apply(action: .place(pieceId: "trigon-1", variantId: 0, origin: BoardPoint(x: 17, y: 3)), by: .blue) == nil)

    // trigon-2 variant 0 is [(0, 0), (1, 0)]: an up and a down triangle side by side.
    #expect(PieceLibrary.pieceById["trigon-2"]?.variants.first == [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0)])
    // Cells (16, 4) and (17, 4): the down triangle (17, 4) shares blue's bottom edge.
    #expect(!state.canPlace(pieceId: "trigon-2", variantId: 0, origin: BoardPoint(x: 16, y: 4), playerId: .blue))
    // Cells (17, 5) and (18, 5) do not touch blue at all.
    #expect(!state.canPlace(pieceId: "trigon-2", variantId: 0, origin: BoardPoint(x: 17, y: 5), playerId: .blue))
    // Cells (19, 3) and (20, 3) meet blue's triangle only at its lower right corner.
    #expect(state.canPlace(pieceId: "trigon-2", variantId: 0, origin: BoardPoint(x: 19, y: 3), playerId: .blue))
    // Cells (16, 2) and (17, 2) sit above, touching only blue's apex.
    #expect(state.canPlace(pieceId: "trigon-2", variantId: 0, origin: BoardPoint(x: 16, y: 2), playerId: .blue))

    // Other colours may share an edge with blue.
    state.board[BoardPoint(x: 25, y: 6)] = .yellow
    state.board[BoardPoint(x: 18, y: 3)] = .yellow
    #expect(state.canPlace(pieceId: "trigon-2", variantId: 0, origin: BoardPoint(x: 19, y: 3), playerId: .blue))
    // The down triangle (16, 3) shares an edge with blue and a corner with yellow's (18, 3).
    #expect(state.canPlace(pieceId: "trigon-1", variantId: 1, origin: BoardPoint(x: 15, y: 3), playerId: .yellow))
  }

  @Test
  func trigonLegalMovesAreAllAcceptedByTheRules() {
    var state = GameState(gameId: "TRIGON", players: [.blue, .yellow, .red, .green], authorityId: .blue, edition: .trigon)
    let generator = LegalMoveGenerator()
    for _ in 0..<12 {
      let player = state.activePlayerId
      let moves = generator.legalMoves(for: state, playerId: player, maxCount: nil)
      #expect(!moves.isEmpty)
      for move in moves {
        guard case let .place(pieceId, variantId, origin) = move else { continue }
        #expect(state.canPlace(pieceId: pieceId, variantId: variantId, origin: origin, playerId: player))
      }
      #expect(state.hasAnyLegalMove(for: player) == (moves != [.pass]))
      #expect(state.apply(action: moves[0], by: player) == nil)
    }
  }

  @Test(arguments: [2, 3, 4])
  func trigonGamePlaysToTheEnd(playerCount: Int) {
    let players = Array(PlayerID.allCases.prefix(playerCount))
    var state = GameState(gameId: "TRIGON-\(playerCount)", players: players, authorityId: .blue, edition: .trigon)
    let generator = LegalMoveGenerator()
    var turns = 0
    while state.phase != .finished && turns < 200 {
      let player = state.activePlayerId
      let moves = generator.legalMoves(for: state, playerId: player, maxCount: 8)
      let move = moves[turns % moves.count]
      #expect(state.apply(action: move, by: player) == nil)
      turns += 1
    }
    #expect(state.phase == .finished)

    let geometry = state.geometry
    for index in state.board.indices where state.board[index] != nil {
      #expect(geometry.isPlayable(index: index))
    }
    for player in players {
      let placedCells = state.board.rawCells.filter { $0 == player.compactIndex }.count
      let placedPieces = PieceLibrary.trigonPieces.filter { !state.remainingPieces[player, default: []].contains($0.id) }
      #expect(placedCells == placedPieces.reduce(0) { $0 + $1.baseCells.count })
      #expect(placedCells > 0)
    }
  }

  @Test
  func mctsAgentPlaysLegalTrigonMoves() {
    var state = GameState(gameId: "TRIGON-AI", players: [.blue, .yellow, .red, .green], authorityId: .blue, edition: .trigon)
    let agent = MCTSAgent(
      predictor: HeuristicPolicyValuePredictor(),
      config: MCTSConfiguration(simulations: 24, maxCandidateMoves: 16, temperature: 0)
    )
    var rng = SplitMix64(seed: 7)
    for _ in 0..<8 {
      let player = state.activePlayerId
      let decision = agent.decide(state: state, rng: &rng)
      #expect(decision.selectedAction != .pass)
      #expect(state.apply(action: decision.selectedAction, by: player) == nil)
    }
  }

  @Test
  func learnedPredictorFallsBackToHeuristicOutsideClassic() {
    let state = GameState(gameId: "TRIGON-AI", players: [.blue, .yellow], authorityId: .blue, edition: .trigon)
    let moves = LegalMoveGenerator().legalMoves(for: state, playerId: .blue, maxCount: 12)
    let model = TrainedPolicyValueModel(
      createdAt: defaultDate,
      label: "fully-learned",
      policyBlend: 1,
      valueBlend: 1,
      passBias: 3,
      actionBiasByKey: [:],
      pieceBiasById: ["trigon-6a": 5],
      valueModel: LinearValueModel(intercept: 0.5, leadWeight: 1, progressWeight: 1, occupancyWeight: 1, playerBiasById: [:]),
      metrics: ModelTrainingMetrics(
        positionCount: 0, uniqueActionCount: 0, storedActionBiasCount: 0,
        uniquePieceCount: 0, valueMSE: 0, averageTarget: 0
      )
    )
    let learned = LearnedPolicyValuePredictor(model: model).predict(state: state, legalMoves: moves)
    let heuristic = HeuristicPolicyValuePredictor().predict(state: state, legalMoves: moves)
    #expect(learned.priors == heuristic.priors)
    #expect(learned.values == heuristic.values)
  }

  // MARK: - Persistence compatibility

  @Test
  func classicStateDecodesFromJSONWithoutEditionOrWidth() throws {
    var state = GameState(gameId: "LEGACY", players: [.blue, .yellow], authorityId: .blue, now: defaultDate)
    _ = state.apply(action: .place(pieceId: "mono-1", variantId: 0, origin: BoardPoint(x: 0, y: 0)), by: .blue)

    let encoded = try JSONEncoder().encode(state)
    var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(json["edition"] == nil)
    var board = try #require(json["board"] as? [String: Any])
    board.removeValue(forKey: "width")
    json["board"] = board

    let legacy = try JSONSerialization.data(withJSONObject: json)
    let decoded = try JSONDecoder().decode(GameState.self, from: legacy)
    #expect(decoded == state)
    #expect(decoded.edition == .classic)
    #expect(decoded.computeStateFingerprint() == state.stateFingerprint)
  }

  @Test
  func trigonStateRoundTripsThroughJSON() throws {
    var state = GameState(gameId: "TRIGON-JSON", players: [.blue, .yellow, .red], authorityId: .blue, now: defaultDate, edition: .trigon)
    _ = state.apply(action: .place(pieceId: "trigon-1", variantId: 0, origin: BoardPoint(x: 17, y: 3)), by: .blue)

    let decoded = try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(state))
    #expect(decoded == state)
    #expect(decoded.edition == .trigon)
    #expect(decoded.board.width == 35)
    #expect(decoded.board[BoardPoint(x: 17, y: 3)] == .blue)
    #expect(decoded.geometry.playableCellCount == 384)

    let classic = GameState(gameId: "TRIGON-JSON", players: [.blue, .yellow, .red], authorityId: .blue, now: defaultDate)
    #expect(classic.stateFingerprint != GameState(
      gameId: "TRIGON-JSON", players: [.blue, .yellow, .red], authorityId: .blue, now: defaultDate, edition: .trigon
    ).stateFingerprint)
  }
}
