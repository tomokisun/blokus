import AICore
import Domain
import Foundation
import Testing

extension AppBaseSuite {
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
