import Foundation
import KadoAI

struct ChoiceProfile {
  private var firstPair = Average()
  private var opening = Average()
  private var topFour = Average()
  private var topShortlist = Average()
  private var middle = Alternatives()
  private var late = Alternatives()

  mutating func record(_ decision: MoveAnalysis) {
    guard let forecast = decision.forecastPercentile else { return }
    let turn = decision.piecesPlaced
    let precision = exp(-6 * decision.normalizedLoss)
    let better = ((1 - decision.rankPercentile) * Double(decision.legalMoveCount - 1)).rounded()
    if turn < 2 { firstPair.include(precision) }
    if turn < 3 { opening.include(precision) }
    if turn < 4 { topFour.include(better < 4 ? 1 : 0) }
    if turn >= 3 {
      let candidate = better < Double(PolicyEncoding.candidates)
      topShortlist.include(candidate ? 1 : 0)
      if turn < 8 {
        middle.include(candidate: candidate, forecast: forecast, precision: precision)
      } else {
        late.include(candidate: candidate, forecast: forecast, precision: precision)
      }
    }
  }

  var features: GameQuality.Features? {
    guard firstPair.count > 0, opening.count >= 2, topShortlist.count >= 4 else { return nil }
    return GameQuality.Features(
      opening.value, firstPair.value, topFour.value, topShortlist.value,
      middle.forecast.value, late.forecast.value, middle.precision.value, late.precision.value)
  }

  private struct Alternatives {
    var forecast = Average()
    var precision = Average()

    mutating func include(candidate: Bool, forecast: Double, precision: Double) {
      self.forecast.include(candidate ? 1 - forecast : 0)
      self.precision.include(candidate ? 1 - precision : 0)
    }
  }

  private struct Average {
    var total = 0.0
    var count = 0
    var value: Double { total / Double(max(1, count)) }
    mutating func include(_ value: Double) {
      total += value
      count += 1
    }
  }
}
