import Foundation
import KadoAI
import KadoRules

package struct GameQuality: Sendable {
  package typealias Features = SIMD8<Double>

  package let development: Features
  package let territory: Features
  package let style: Features
  package let choices: Features?
  package let depth: Features
  package let hasDepthEvidence: Bool
  package let replies: Features
  package let hasReplyEvidence: Bool
  package let decisionCount: Int

  package init?(_ analyses: [MoveAnalysis], for human: Player = .blue) {
    var seen = Set<Int>()
    var profile = ChoiceProfile()
    var opening = PhaseQuality()
    var middle = PhaseQuality()
    var development = PhaseQuality()
    var endgame = PhaseQuality()
    var searched = 0.0
    var matches = 0.0
    var observedReplies = 0
    for decision in analyses.sorted(by: { $0.piecesPlaced < $1.piecesPlaced }) {
      guard decision.player == human, !decision.isForced, decision.legalMoveCount > 3,
        Piece.allCases.indices.contains(decision.piecesPlaced),
        (0...1).contains(decision.rankPercentile), decision.normalizedLoss.isFinite,
        decision.normalizedLoss >= 0, seen.insert(decision.piecesPlaced).inserted
      else { continue }
      profile.record(decision)
      if decision.phase == .endgame {
        endgame.record(decision)
      } else {
        if decision.phase == .opening {
          opening.record(decision)
        } else {
          middle.record(decision)
        }
        development.record(decision)
        if let agreed = decision.matchesReplySearch {
          searched += 1
          if decision.development != nil { observedReplies += 1 }
          if agreed { matches += 1 }
        }
      }
    }
    guard !seen.isEmpty else { return nil }
    let early = development.average ?? endgame.average!
    let late = endgame.average ?? early
    let start = opening.average ?? early
    let middleGame = middle.average ?? early
    let agreement = matches / max(1, searched)
    decisionCount = seen.count
    choices = profile.features
    depth = profile.depthFeatures
    hasDepthEvidence = profile.hasDepthEvidence
    hasReplyEvidence = observedReplies >= 4 && opening.average != nil && middle.average != nil
    replies = Features(
      agreement, agreement * agreement, early.replyCandidate, late.replyCandidate,
      middleGame.replyAgreement, start.topFour, start.precision, start.best)
    self.development = Features(
      early.rank, early.logRank, early.retained, late.rank, late.logRank, late.retained,
      agreement, agreement * agreement)
    territory = Features(
      start.precision, middleGame.precision, late.precision,
      middleGame.forecast, late.forecast, middleGame.best, late.best, start.best)
    style = Features(
      early.referenceLogRank, late.referenceLogRank, early.shortlisted,
      late.shortlisted,
      early.expandedChoice, late.expandedChoice, early.relativeLoss, late.relativeLoss)
  }

  private struct PhaseQuality {
    var rank = 0.0
    var logRank = 0.0
    var retained = 0.0
    var referenceLogRank = 0.0
    var shortlisted = 0.0
    var expandedChoice = 0.0
    var relativeLoss = 0.0
    var precision = 0.0
    var forecast = 0.0
    var best = 0.0
    var replyCandidate = 0.0
    var replyAgreement = 0.0
    var topFour = 0.0
    private var weight = 0.0

    var average: Self? { weight > 0 ? self : nil }

    mutating func record(_ decision: MoveAnalysis) {
      let count = Double(decision.legalMoveCount)
      let importance = min(1, (count / 50).squareRoot())
      weight += importance
      let fraction = importance / weight
      func logPercentile(_ rank: Double) -> Double {
        let better = (1 - rank) * (count - 1)
        return min(1, log(count / (better + 0.5)) / 5)
      }
      func blend(_ original: Double, _ reference: Double) -> Double {
        0.75 * original + 0.25 * reference
      }
      func included(_ rank: Double, among n: Int) -> Double {
        ((1 - rank) * (count - 1)).rounded() < Double(n) ? 1 : 0
      }
      let primaryRank = decision.rankPercentile
      let primaryLoss = decision.normalizedLoss
      let otherRank = decision.development?.rankPercentile ?? primaryRank
      let otherLoss = decision.development?.normalizedLoss ?? primaryLoss
      let candidate = included(otherRank, among: MoveAnalysis.replyCandidateLimit)
      replyCandidate += fraction * (candidate - replyCandidate)
      replyAgreement += fraction * ((decision.matchesReplySearch == true ? 1 : 0) - replyAgreement)
      topFour += fraction * (included(primaryRank, among: 4) - topFour)
      let retainedValue = max(0, 1 - primaryLoss / 3)
      let forecastRank = decision.forecastPercentile ?? primaryRank
      rank += fraction * (blend(otherRank, primaryRank) - rank)
      logRank += fraction * (blend(logPercentile(otherRank), logPercentile(primaryRank)) - logRank)
      retained += fraction * (blend(max(0, 1 - otherLoss / 3), retainedValue) - retained)
      referenceLogRank += fraction * (logPercentile(primaryRank) - referenceLogRank)
      let listed = included(primaryRank, among: PolicyEncoding.candidates)
      shortlisted += fraction * (listed - shortlisted)
      let beyondReplies = decision.development == nil ? 0 : listed * (1 - candidate)
      expandedChoice += fraction * (beyondReplies - expandedChoice)
      relativeLoss += fraction * (min(2, otherLoss) - min(2, primaryLoss) - relativeLoss)
      precision += fraction * (exp(-6 * primaryLoss) - precision)
      forecast += fraction * (forecastRank - forecast)
      best += fraction * ((forecastRank == 1 ? 1 : 0) - best)
    }
  }
}

package struct PerformanceEstimate: Equatable, Sendable {
  package private(set) var rating: Double
  package private(set) var betweenCurveVariance = 0.0

  package init(_ rating: Double) {
    self.rating = rating
  }

  package mutating func blend(_ other: Self, weight: Double) {
    let gap = other.rating - rating
    let within = (1 - weight) * betweenCurveVariance + weight * other.betweenCurveVariance
    betweenCurveVariance = within + weight * (1 - weight) * gap * gap
    rating += weight * gap
  }
}

package struct PerformanceModel: Sendable {
  package let development: PerformanceCurve
  package let territory: PerformanceCurve
  package let style: StyleClassifier
  package let wideSearch: WideSearch?
  package let replySearch: ReplySearch?

  package init(
    development: PerformanceCurve, territory: PerformanceCurve, style: StyleClassifier,
    wideSearch: WideSearch? = nil, replySearch: ReplySearch? = nil
  ) {
    self.development = development
    self.territory = territory
    self.style = style
    self.wideSearch = wideSearch
    self.replySearch = replySearch
  }

  package func estimate(for game: GameQuality) -> PerformanceEstimate {
    var base = PerformanceEstimate(development.rating(for: game.development))
    if let replySearch, game.hasReplyEvidence {
      let probability = replySearch.classifier.probability(game.replies)
      base.blend(.init(replySearch.curve.rating(for: game.replies)), weight: probability)
    }
    var upper = PerformanceEstimate(territory.rating(for: game.territory))
    if let wideSearch, let features = game.choices {
      let probability = wideSearch.classifier.weight(features, supportedBy: wideSearch.support)
      upper.blend(.init(wideSearch.rating(for: game)), weight: probability)
    }
    base.blend(upper, weight: style.probability(game.style))
    return base
  }

  package struct ReplySearch: Sendable {
    package let classifier: StyleClassifier
    package let curve: PerformanceCurve

    package init(classifier: StyleClassifier, curve: PerformanceCurve) {
      self.classifier = classifier
      self.curve = curve
    }
  }

  package struct WideSearch: Sendable {
    package let classifier: StyleClassifier
    package let support: StyleClassifier
    package let elo: Double
    package let depth: PerformanceCurve?

    package func rating(for game: GameQuality) -> Double {
      guard game.hasDepthEvidence, let depth else { return elo }
      return depth.rating(for: game.depth)
    }

    package init(
      classifier: StyleClassifier, support: StyleClassifier, elo: Double,
      depth: PerformanceCurve? = nil
    ) {
      self.depth = depth
      self.classifier = classifier
      self.support = support
      self.elo = elo
    }
  }
}

package struct StyleClassifier: Sendable {
  package let weights: GameQuality.Features
  package let intercept: Double

  package init(weights: GameQuality.Features, intercept: Double) {
    self.weights = weights
    self.intercept = intercept
  }

  package func weight(_ features: GameQuality.Features, supportedBy support: Self) -> Double {
    probability(features) * support.probability(features)
  }

  package func probability(_ features: GameQuality.Features) -> Double {
    1 / (1 + exp(-intercept - (weights * features).sum()))
  }
}

package struct PerformanceCurve: Sendable {
  package struct Knot: Sendable {
    package let quality: Double
    package let elo: Double

    package init(_ quality: Double, _ elo: Double) {
      self.quality = quality
      self.elo = elo
    }
  }

  package let weights: GameQuality.Features
  package let knots: [Knot]

  package init(weights: GameQuality.Features, knots: [Knot]) {
    self.weights = weights
    self.knots = knots
  }

  package func rating(for features: GameQuality.Features) -> Double {
    rating(at: (weights * features).sum())
  }

  package func rating(at quality: Double) -> Double {
    guard let index = knots.firstIndex(where: { $0.quality >= quality }) else {
      return knots.last!.elo
    }
    guard index > 0 else { return knots[0].elo }
    let lower = knots[index - 1]
    let upper = knots[index]
    let fraction = (quality - lower.quality) / (upper.quality - lower.quality)
    return lower.elo + fraction * (upper.elo - lower.elo)
  }
}
