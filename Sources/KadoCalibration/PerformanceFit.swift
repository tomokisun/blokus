import Foundation
import KadoAI
import KadoMatchmaking

struct PerformanceSample: Sendable {
  let level: Level
  let game: GameQuality
  let fold: Int

  var elo: Double { Double(level.elo) }
  var usesTerritory: Bool { level.usesTerritory }
  var searchesReplies: Bool { !usesTerritory && level.rawValue >= 17 }
  var usesPreciseOpening: Bool { level.rawValue >= 23 }
}

struct PerformanceFit {
  let model: PerformanceModel
  let uncertainty: PerformanceUncertainty
  let validationErrors: [Double]

  static func fit(_ samples: [PerformanceSample]) throws -> Self {
    let folds = Set(samples.map(\.fold)).sorted()
    guard folds.count > 1 else { throw CalibrationError.insufficientResults }
    var predictions = [PerformanceEstimate](repeating: .init(0), count: samples.count)
    for fold in folds {
      let model = try fitModel(samples.filter { $0.fold != fold })
      for (index, sample) in samples.enumerated() where sample.fold == fold {
        predictions[index] = model.estimate(for: sample.game)
      }
    }
    let residuals = zip(samples, predictions).map { sample, estimate in
      PerformanceResidual(
        error: estimate.rating - sample.elo, decisions: sample.game.decisionCount,
        betweenCurveVariance: estimate.betweenCurveVariance)
    }
    return try Self(
      model: fitModel(samples), uncertainty: .fit(residuals),
      validationErrors: residuals.map(\.error))
  }

  private static func fitModel(_ samples: [PerformanceSample]) throws -> PerformanceModel {
    guard Set(samples.map(\.level)).count == Level.allCases.count else {
      throw CalibrationError.insufficientResults
    }
    let older = samples.filter { !$0.usesTerritory }
    let newer = samples.filter(\.usesTerritory)
    guard let lower = older.map(\.elo).max(), let higher = newer.map(\.elo).min() else {
      throw CalibrationError.insufficientResults
    }
    let midpoint = (lower + higher) / 2
    let examples = newer.filter { $0.game.choices != nil }
    let usable =
      examples.contains { $0.level > .strongestSearch }
      && examples.contains { $0.level <= .strongestSearch }
    let reference = usable ? newer.filter { $0.level <= .strongestSearch } : newer
    let territory = try curve(reference, features: \.territory, floor: midpoint)
    let upper = try SearchCalibration(
      territory: territory,
      wideSearch: usable ? fitWideSearch(examples, curve: territory) : nil
    ).balanced(on: examples)
    return try PerformanceModel(
      development: curve(older, features: \.development, ceiling: midpoint),
      territory: upper.territory,
      style: NonnegativeRegression.classifier(
        samples.map(\.game.style), positive: samples.map(\.usesTerritory)),
      wideSearch: upper.wideSearch,
      replySearch: fitReplies(older, ceiling: midpoint))
  }

  private static func fitReplies(_ samples: [PerformanceSample], ceiling: Double) throws
    -> PerformanceModel.ReplySearch?
  {
    let observed = samples.filter { $0.game.hasReplyEvidence }
    let searched = observed.filter(\.searchesReplies)
    guard let low = observed.filter({ !$0.searchesReplies }).map(\.elo).max(),
      let high = searched.map(\.elo).min(), Set(searched.map(\.level)).count >= 2
    else { return nil }
    let classifier = try NonnegativeRegression.classifier(
      observed.map(\.game.replies), positive: observed.map(\.searchesReplies))
    let specialised = try curve(
      searched, features: \.replies, floor: (low + high) / 2, ceiling: ceiling)
    return .init(classifier: classifier, curve: specialised)
  }

  private static func fitWideSearch(_ samples: [PerformanceSample], curve: PerformanceCurve) throws
    -> PerformanceModel.WideSearch
  {
    let signatures = samples.compactMap(\.game.choices)
    let classifier = try NonnegativeRegression.classifier(
      signatures, positive: samples.map { $0.level > .strongestSearch })
    let support = try NonnegativeRegression.classifier(
      signatures, positive: samples.map(\.usesPreciseOpening))
    let upper = samples.filter { $0.level > .strongestSearch }
    var total = 0.0
    var weight = 0.0
    for sample in upper {
      guard let choices = sample.game.choices else { throw CalibrationError.insufficientResults }
      let p = classifier.weight(choices, supportedBy: support)
      total += sample.elo - (1 - p) * curve.rating(for: sample.game.territory)
      weight += p
    }
    let ratings = Set(upper.map(\.elo)).sorted()
    guard weight > 0, let last = ratings.last else { throw CalibrationError.insufficientResults }
    let next = ratings.dropLast().last ?? Double(Level.strongestSearch.elo)
    let ceiling = last + (last - next) / 2
    let deep = upper.filter(\.game.hasDepthEvidence)
    var depth: PerformanceCurve?
    if ratings.count >= 3, Set(deep.map(\.elo)).count == ratings.count {
      let floor = (Double(Level.strongestSearch.elo) + ratings[0]) / 2
      let raw = try Self.curve(deep, features: \.depth, floor: floor, ceiling: ceiling)
      var residual = 0.0
      var assigned = 0.0
      for sample in deep {
        guard let features = sample.game.choices else { throw CalibrationError.insufficientResults }
        let p = classifier.weight(features, supportedBy: support)
        let reference = curve.rating(for: sample.game.territory)
        let deeper = raw.rating(for: sample.game.depth)
        residual += sample.elo - ((1 - p) * reference + p * deeper)
        assigned += p
      }
      guard assigned > 0 else { throw CalibrationError.insufficientResults }
      let shift = residual / assigned
      depth = PerformanceCurve(
        weights: raw.weights,
        knots: raw.knots.map {
          .init($0.quality, min(ceiling, max(floor, $0.elo + shift)))
        })
    }
    return .init(
      classifier: classifier, support: support,
      elo: min(total / weight, ceiling), depth: depth)
  }

  private static func curve(
    _ samples: [PerformanceSample], features: KeyPath<GameQuality, GameQuality.Features>,
    floor: Double? = nil, ceiling: Double? = nil
  ) throws -> PerformanceCurve {
    let groups = Dictionary(grouping: samples, by: \.level)
    let inputs = samples.map { $0.game[keyPath: features] }
    let weights = try NonnegativeRegression.weights(inputs, target: samples.map(\.elo))
    var pools = [Pool]()
    for level in groups.keys.sorted() {
      let observations = groups[level]!
      let total = observations.reduce(0.0) { $0 + ($1.game[keyPath: features] * weights).sum() }
      var pool = Pool(
        quality: total, elo: Double(level.elo * observations.count), games: observations.count)
      while let last = pools.last, last.mean >= pool.mean {
        pool.merge(pools.removeLast())
      }
      pools.append(pool)
    }
    guard pools.count >= 2 else { throw CalibrationError.insufficientResults }
    var knots = pools.map(\.knot)
    let best = knots[knots.count - 1]
    let previous = knots[knots.count - 2]
    let maximum = ceiling ?? best.elo + (best.elo - previous.elo) / 2
    let lowerAnchor = knots[max(0, knots.count - 4)]
    let slope = (best.elo - lowerAnchor.elo) / (best.quality - lowerAnchor.quality)
    knots.append(.init(best.quality + (maximum - best.elo) / slope, maximum))
    if let floor {
      let first = knots[0]
      let upper = knots[min(3, pools.count - 1)]
      let slope = (upper.elo - first.elo) / (upper.quality - first.quality)
      knots.insert(.init(first.quality - (first.elo - floor) / slope, floor), at: 0)
    }
    return PerformanceCurve(weights: weights, knots: knots)
  }

  private struct Pool {
    var quality: Double
    var elo: Double
    var games: Int
    var mean: Double { quality / Double(games) }
    var knot: PerformanceCurve.Knot { .init(mean, elo / Double(games)) }

    mutating func merge(_ other: Self) {
      quality += other.quality
      elo += other.elo
      games += other.games
    }
  }
}
