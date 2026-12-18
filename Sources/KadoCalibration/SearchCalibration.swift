import KadoAI
import KadoMatchmaking

struct SearchCalibration {
  let territory: PerformanceCurve
  let wideSearch: PerformanceModel.WideSearch?

  func balanced(on samples: [PerformanceSample]) -> Self {
    guard let wideSearch, let depth = wideSearch.depth, let floor = territory.knots.first
    else { return self }
    var adjustment = 0.0
    var mass = 0.0
    var upper = [PerformanceSample]()
    for sample in samples {
      if sample.level > .strongestSearch {
        upper.append(sample)
        continue
      }
      let game = sample.game
      guard let features = game.choices else { continue }
      let weight = wideSearch.classifier.weight(features, supportedBy: wideSearch.support)
      let lower = territory.rating(for: game.territory)
      let higher = wideSearch.rating(for: game)
      let estimate = lower + weight * (higher - lower)
      adjustment += (1 - weight) * (sample.elo - estimate)
      mass += 1 - weight
    }
    guard mass > 0, !upper.isEmpty else { return self }
    let shifted = PerformanceCurve(
      weights: territory.weights,
      knots: [floor]
        + territory.knots.dropFirst().map {
          .init($0.quality, max(floor.elo, $0.elo + adjustment / mass))
        })
    var classifier = wideSearch.classifier
    var support = wideSearch.support
    for _ in 0..<20 {
      var residual = 0.0
      var slope = 0.0
      for sample in upper {
        let game = sample.game
        guard let features = game.choices else { continue }
        let choice = classifier.probability(features)
        let opening = support.probability(features)
        let lower = shifted.rating(for: game.territory)
        let higher = wideSearch.rating(for: game)
        let increase = choice * opening * (higher - lower)
        residual += sample.elo - lower - increase
        slope += increase * (2 - choice - opening)
      }
      guard slope > 0 else { return self }
      let correction = residual / slope
      if abs(correction) < 1e-8 {
        return Self(
          territory: shifted,
          wideSearch: .init(
            classifier: classifier, support: support, elo: wideSearch.elo, depth: depth))
      }
      classifier = classifier.shifted(by: correction)
      support = support.shifted(by: correction)
    }
    return self
  }
}

extension StyleClassifier {
  fileprivate func shifted(by correction: Double) -> Self {
    Self(weights: weights, intercept: intercept + correction)
  }
}
