import Foundation
import KadoAI

struct ChoiceProfile {
  private var firstPair = Average()
  private var opening = Average()
  private var topFour = Average()
  private var topShortlist = Average()
  private var middle = Alternatives()
  private var late = Alternatives()
  private var depth = SearchDepth()

  mutating func record(_ decision: MoveAnalysis) {
    guard let forecast = decision.forecastPercentile else { return }
    let turn = decision.piecesPlaced
    let precision = exp(-6 * decision.normalizedLoss)
    let better = ((1 - decision.rankPercentile) * Double(decision.legalMoveCount - 1)).rounded()
    depth.record(turn: turn, better: better, forecast: forecast, loss: decision.valueLoss)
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
      middle.forecastLoss.value, late.forecastLoss.value, middle.squareRootLoss.value,
      late.squareRootLoss.value
    )
  }

  var depthFeatures: GameQuality.Features { depth.features }
  var hasDepthEvidence: Bool { depth.supported }

  private struct SearchDepth {
    private var openingFour = Average()
    private var openingEight = Average()
    private var wide = Average()
    private var earlyMiss = Average()
    private var middleMiss = Average()
    private var lateFour = Average()
    private var lateMiss = Average()
    private var tradeoff = Average()

    mutating func record(turn: Int, better: Double, forecast: Double, loss: Double?) {
      guard turn >= 2, let loss, loss.isFinite, loss >= 0 else { return }
      let competitive = better < Double(PolicyEncoding.candidates)
      if turn < 13 { wide.include(competitive && better >= 16 ? 1 : 0) }
      if turn < 4 {
        openingFour.include(competitive && better >= 4 ? 1 : 0)
        openingEight.include(competitive && better >= 8 ? 1 : 0)
      } else if turn < 13 {
        tradeoff.include(competitive ? min(1, loss / 6) : 0)
        let outsideForecast = competitive && forecast == 0 ? 1.0 : 0
        if turn < 8 {
          earlyMiss.include(outsideForecast)
        } else {
          middleMiss.include(outsideForecast)
        }
      } else {
        lateFour.include(competitive && better >= 4 ? 1 : 0)
        lateMiss.include(competitive && forecast < 1 ? 1 : 0)
      }
    }

    var supported: Bool {
      openingFour.count > 0 && earlyMiss.count >= 2 && middleMiss.count >= 2 && lateFour.count > 0
    }

    var features: GameQuality.Features {
      GameQuality.Features(
        openingFour.value, openingEight.value, wide.value, earlyMiss.value, middleMiss.value,
        lateFour.value, lateMiss.value, tradeoff.value)
    }
  }

  private struct Alternatives {
    var forecastLoss = Average()
    var squareRootLoss = Average()

    mutating func include(candidate: Bool, forecast: Double, precision: Double) {
      let loss = candidate ? 1 - precision : 0
      forecastLoss.include(loss * (1 - forecast))
      squareRootLoss.include(loss.squareRoot())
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
