import Foundation
import KadoAI
import KadoMatchmaking

struct PerformanceSample: Sendable {
  let level: Level
  let game: GameQuality
  let fold: Int

  var elo: Double { Double(level.elo) }
}

struct PerformanceFit {
  private typealias Features = GameQuality.Features

  let curve: PerformanceCurve
  let singleDecisionVariance: Double
  let validationErrors: [Double]

  static func fit(_ samples: [PerformanceSample]) throws -> Self {
    let folds = Set(samples.map(\.fold)).sorted()
    guard folds.count > 1 else { throw CalibrationError.insufficientResults }
    var errors = [Double](repeating: 0, count: samples.count)
    for fold in folds {
      let model = try fitCurve(samples.filter { $0.fold != fold })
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
      curve: try fitCurve(samples), singleDecisionVariance: variance, validationErrors: errors)
  }

  private static func fitCurve(_ samples: [PerformanceSample]) throws -> PerformanceCurve {
    let groups = Dictionary(grouping: samples, by: \.level)
    guard groups.count == Level.allCases.count else { throw CalibrationError.insufficientResults }
    let weights = try regression(samples)
    var pools = [Pool]()
    for level in Level.allCases {
      let observations = groups[level]!
      let total = observations.reduce(0.0) { $0 + ($1.game.features * weights).sum() }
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
    let halfStep = (best.elo - previous.elo) / 2
    let lowerAnchor = knots[max(0, knots.count - 4)]
    let slope = (best.elo - lowerAnchor.elo) / (best.quality - lowerAnchor.quality)
    knots.append(.init(best.quality + halfStep / slope, best.elo + halfStep))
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

  private static func regression(_ samples: [PerformanceSample]) throws -> Features {
    let n = Double(samples.count)
    let center = samples.reduce(Features.zero) { $0 + $1.game.features } / n
    let mean = samples.reduce(0.0) { $0 + $1.elo } / n
    var covariance = Array(repeating: Features.zero, count: Features.scalarCount)
    var target = Features.zero
    for sample in samples {
      let x = sample.game.features - center
      target += x * (sample.elo - mean)
      for i in x.indices { covariance[i] += x * x[i] }
    }
    var coefficients = Features.zero
    let ridge = n * 0.0001
    for _ in 0..<500 {
      let previous = coefficients
      for i in coefficients.indices {
        coefficients[i] = 0
        let residual = target[i] - (covariance[i] * coefficients).sum()
        coefficients[i] = max(0, residual / (covariance[i][i] + ridge))
      }
      let change = coefficients - previous
      if (change * change).sum() < 1e-12 { break }
    }
    guard coefficients.sum() > 0 else { throw CalibrationError.insufficientResults }
    return coefficients / coefficients.sum()
  }
}
