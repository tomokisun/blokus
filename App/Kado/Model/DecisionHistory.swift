import KadoAI
import KadoMatchmaking
import KadoRules

struct HumanDecision: Sendable {
  let index: Int
  let before: Position
  let move: Move

  func accepts(_ result: MoveAnalysis) -> Bool {
    result.player == .blue && result.piecesPlaced == index && result.move == move
      && result.analyserID == GamePerformance.analyserID
      && result.legalMoveCount > 0 && (0...1).contains(result.rankPercentile)
      && result.normalizedLoss.isFinite && result.normalizedLoss >= 0
      && result.forecastPercentile.map { (0...1).contains($0) } != false
      && result.development.map {
        (0...1).contains($0.rankPercentile) && $0.normalizedLoss.isFinite
          && $0.normalizedLoss >= 0
      } != false
  }
}

struct DecisionHistory: Sendable {
  private(set) var pending: [HumanDecision] = []
  private(set) var completed: [MoveAnalysis] = []
  private(set) var expired = Set<Int>()

  mutating func remember(_ move: Move, before: Position) {
    let index = Piece.allCases.count - before[.blue].inventory.piecesLeft
    pending.append(HumanDecision(index: index, before: before, move: move))
  }

  mutating func resolve(_ index: Int, result: MoveAnalysis?) {
    guard let offset = pending.firstIndex(where: { $0.index == index }) else { return }
    let decision = pending.remove(at: offset)
    if let result, decision.accepts(result) {
      completed.append(result)
    } else {
      expired.insert(index)
    }
  }

  mutating func restore(_ results: [MoveAnalysis], expired: Set<Int>) {
    for result in results where pending.contains(where: { $0.accepts(result) }) {
      resolve(result.piecesPlaced, result: result)
    }
    for index in expired { resolve(index, result: nil) }
  }
}
