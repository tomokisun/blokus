import Foundation
import KadoAI
import KadoMatchmaking

struct PerformanceSample: Sendable {
  let level: Level
  let game: GameQuality
  let fold: Int

  var elo: Double { Double(level.elo) }
  var usesTerritory: Bool { level > SelfPlay.anchors.last! }
}

struct PerformanceFit {
  let model: PerformanceModel
  let singleDecisionVariance: Double
  let validationErrors: [Double]

  static func fit(_ samples: [PerformanceSample]) throws -> Self {
    let folds = Set(samples.map(\.fold)).sorted()
    guard folds.count > 1 else { throw CalibrationError.insufficientResults }
    var errors = [Double](repeating: 0, count: samples.count)
    for fold in folds {
      let model = try fitModel(samples.filter { $0.fold != fold })
      for (index, sample) in samples.enumerated() where sample.fold == fold {
        errors[index] = model.rating(for: sample.game) - sample.elo
      }
    }
    let variance =
      zip(samples, errors).reduce(0.0) { sum, item in
        sum + Double(item.0.game.decisionCount) * item.1 * item.1
      } / Double(samples.count)
    guard variance.isFinite, variance > 0 else { throw CalibrationError.insufficientResults }
    return Self(
      model: try fitModel(samples), singleDecisionVariance: variance, validationErrors: errors)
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
    return try PerformanceModel(
      development: curve(older, features: \.development, ceiling: midpoint),
      territory: curve(newer, features: \.territory, floor: midpoint),
      style: NonnegativeRegression.classifier(samples))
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
