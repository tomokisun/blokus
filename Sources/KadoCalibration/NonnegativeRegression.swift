import Foundation
import KadoMatchmaking

enum NonnegativeRegression {
  typealias Features = GameQuality.Features

  static func weights(_ inputs: [Features], target: [Double]) throws -> Features {
    let unit = Array(repeating: 1.0, count: target.count)
    let fitted = solve(inputs, target: target, importance: unit, penalty: 0.0001)
    guard fitted.weights.sum() > 0 else { throw CalibrationError.insufficientResults }
    return fitted.weights / fitted.weights.sum()
  }

  static func classifier(_ inputs: [Features], positive: [Bool]) throws -> StyleClassifier {
    guard inputs.count == positive.count, !inputs.isEmpty else {
      throw CalibrationError.insufficientResults
    }
    var model = StyleClassifier(weights: .zero, intercept: 0)
    for _ in 0..<40 {
      var target = [Double]()
      var importance = [Double]()
      for (features, isPositive) in zip(inputs, positive) {
        let probability = model.probability(features)
        let curvature = max(1e-7, probability * (1 - probability))
        let residual = (isPositive ? 1.0 : 0) - probability
        let logOdds = model.intercept + (model.weights * features).sum()
        target.append(logOdds + residual / curvature)
        importance.append(curvature)
      }
      let fitted = solve(inputs, target: target, importance: importance, penalty: 0.00001)
      let change = fitted.weights - model.weights
      let shift = fitted.intercept - model.intercept
      model = StyleClassifier(weights: fitted.weights, intercept: fitted.intercept)
      if (change * change).sum() + shift * shift < 1e-10 { break }
    }
    guard model.intercept.isFinite, model.weights.sum().isFinite else {
      throw CalibrationError.insufficientResults
    }
    return model
  }

  private static func solve(
    _ inputs: [Features], target: [Double], importance: [Double], penalty: Double
  ) -> (weights: Features, intercept: Double) {
    let total = importance.reduce(0, +)
    let center = inputs.indices.reduce(Features.zero) { $0 + inputs[$1] * importance[$1] } / total
    let mean = inputs.indices.reduce(0.0) { $0 + target[$1] * importance[$1] } / total
    var covariance = Array(repeating: Features.zero, count: Features.scalarCount)
    var crossProduct = Features.zero
    for index in inputs.indices {
      let x = inputs[index] - center
      let weighted = x * importance[index]
      crossProduct += weighted * (target[index] - mean)
      for i in x.indices { covariance[i] += weighted * x[i] }
    }
    var weights = Features.zero
    let ridge = Double(inputs.count) * penalty
    for _ in 0..<500 {
      let previous = weights
      for i in weights.indices {
        weights[i] = 0
        let residual = crossProduct[i] - (covariance[i] * weights).sum()
        weights[i] = max(0, residual / (covariance[i][i] + ridge))
      }
      let change = weights - previous
      if (change * change).sum() < 1e-12 { break }
    }
    return (weights, mean - (center * weights).sum())
  }
}
