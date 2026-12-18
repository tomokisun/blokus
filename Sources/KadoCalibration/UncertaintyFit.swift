import KadoMatchmaking

struct PerformanceResidual {
  let error: Double
  let decisions: Int
  let betweenCurveVariance: Double

  var singleDecisionVariance: Double { Double(decisions) * error * error }
}

extension PerformanceUncertainty {
  static func fit(_ residuals: [PerformanceResidual]) throws -> Self {
    guard !residuals.isEmpty else { throw CalibrationError.insufficientResults }
    let variance = residuals.map(\.singleDecisionVariance).mean
    let disagreement = residuals.map(\.betweenCurveVariance).mean
    guard variance.isFinite, variance > 0, disagreement.isFinite else {
      throw CalibrationError.insufficientResults
    }
    var covariance = 0.0
    var spread = 0.0
    for residual in residuals {
      let delta = residual.betweenCurveVariance - disagreement
      covariance += delta * (residual.singleDecisionVariance - variance)
      spread += delta * delta
    }
    let weight = spread > 0 ? max(0, covariance / spread) : 0
    let baseline = variance - weight * disagreement
    guard baseline > 0, weight.isFinite else {
      return Self(singleDecisionVariance: variance, disagreementWeight: 0)
    }
    return Self(singleDecisionVariance: baseline, disagreementWeight: weight)
  }
}
