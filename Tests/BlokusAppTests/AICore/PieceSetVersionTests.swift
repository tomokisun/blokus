import AICore
import Domain
import Foundation
import Testing

extension AppBaseSuite {
  @Test
  func trainingDataFromAnotherPieceSetIsSkipped() throws {
    let path = FileManager.default.temporaryDirectory
      .appendingPathComponent("PieceSetVersion-\(UUID().uuidString).ndjson")
    defer { try? FileManager.default.removeItem(at: path) }

    let positions = [
      pieceSetPosition(ply: 0, pieceSetVersion: PieceLibrary.currentVersion),
      pieceSetPosition(ply: 1, pieceSetVersion: PieceLibrary.currentVersion - 1),
      pieceSetPosition(ply: 2, pieceSetVersion: nil),
    ]
    let encoder = JSONEncoder()
    var data = Data()
    for position in positions {
      data.append(try encoder.encode(position))
      data.append(0x0A)
    }
    try data.write(to: path)

    let loaded = try TrainingDatasetReader.loadPositions(from: path)
    #expect(loaded.map(\.ply) == [0])
  }

  @Test
  func placementBiasesFromAnotherPieceSetAreIgnored() {
    let state = GameState(gameId: "GAME-AI", players: [.blue, .yellow], authorityId: .blue)
    let favored = CommandAction.place(pieceId: "penta-T-5", variantId: 0, origin: BoardPoint(x: 0, y: 0))
    let other = CommandAction.place(pieceId: "penta-N-5", variantId: 0, origin: BoardPoint(x: 0, y: 0))

    func priors(pieceSetVersion: Int?) -> [CommandAction: Double] {
      let model = TrainedPolicyValueModel(
        pieceSetVersion: pieceSetVersion,
        createdAt: defaultDate,
        label: "piece-set",
        policyBlend: 1,
        valueBlend: 0,
        passBias: 0,
        actionBiasByKey: [favored.aiActionKey: 5],
        pieceBiasById: ["penta-T-5": 1],
        valueModel: LinearValueModel(
          intercept: 0, leadWeight: 0, progressWeight: 0, occupancyWeight: 0, playerBiasById: [:]
        ),
        metrics: ModelTrainingMetrics(
          positionCount: 0, uniqueActionCount: 0, storedActionBiasCount: 0,
          uniquePieceCount: 0, valueMSE: 0, averageTarget: 0
        )
      )
      return LearnedPolicyValuePredictor(model: model)
        .predict(state: state, legalMoves: [favored, other])
        .priors
    }

    #expect(priors(pieceSetVersion: PieceLibrary.currentVersion)[favored, default: 0] > 0.99)
    for staleVersion in [nil, PieceLibrary.currentVersion - 1] {
      let stale = priors(pieceSetVersion: staleVersion)
      #expect(abs(stale[favored, default: 0] - 0.5) < 1e-9)
      #expect(abs(stale[other, default: 0] - 0.5) < 1e-9)
    }
  }
}

private func pieceSetPosition(ply: Int, pieceSetVersion: Int?) -> TrainingPosition {
  let action = CommandAction.place(pieceId: "penta-T-5", variantId: 0, origin: BoardPoint(x: 0, y: 0))
  return TrainingPosition(
    gameId: "G-PIECE-SET",
    ply: ply,
    activePlayer: .blue,
    boardEncoding: Array(repeating: 0, count: BoardConstants.boardCellCount),
    selectedAction: action,
    policy: [MovePolicyEntry(action: action, probability: 1)],
    outcomeByPlayer: [PlayerValue(playerId: .blue, value: 0)],
    pieceSetVersion: pieceSetVersion
  )
}
