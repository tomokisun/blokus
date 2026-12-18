package struct PerformanceUncertainty: Equatable, Sendable {
  package let singleDecisionVariance: Double
  package let disagreementWeight: Double

  package init(singleDecisionVariance: Double, disagreementWeight: Double) {
    self.singleDecisionVariance = singleDecisionVariance
    self.disagreementWeight = disagreementWeight
  }

  package func deviation(decisions: Int, betweenCurveVariance: Double) -> Double {
    let variance = singleDecisionVariance + disagreementWeight * betweenCurveVariance
    return (variance / Double(decisions)).squareRoot()
  }
}
