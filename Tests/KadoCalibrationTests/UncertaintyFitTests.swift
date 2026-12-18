import KadoMatchmaking
import Testing

@testable import KadoCalibration

struct UncertaintyFitTests {
  @Test func theHeldOutErrorDeterminesHowMuchDisagreementMatters() throws {
    let fit = try PerformanceUncertainty.fit([
      PerformanceResidual(error: -10, decisions: 4, betweenCurveVariance: 0),
      PerformanceResidual(error: 20, decisions: 4, betweenCurveVariance: 600),
      PerformanceResidual(error: -40, decisions: 1, betweenCurveVariance: 600),
    ])
    #expect(fit.singleDecisionVariance == 400)
    #expect(fit.disagreementWeight == 2)
    #expect(fit.deviation(decisions: 4, betweenCurveVariance: 0) == 10)
    #expect(fit.deviation(decisions: 4, betweenCurveVariance: 600) == 20)
    #expect(fit.deviation(decisions: 1, betweenCurveVariance: 600) == 40)
  }

  @Test func anUninformativeOrReversedSignalKeepsThePooledError() throws {
    for variance in [0.0, 600.0] {
      let fit = try PerformanceUncertainty.fit([
        PerformanceResidual(error: -10, decisions: 4, betweenCurveVariance: variance),
        PerformanceResidual(error: 20, decisions: 4, betweenCurveVariance: 0),
      ])
      #expect(fit.singleDecisionVariance == 1000)
      #expect(fit.disagreementWeight == 0)
    }
  }

  @Test func aFitCannotGiveAZeroErrorBarToARecordWithOneDecision() throws {
    let fit = try PerformanceUncertainty.fit([
      PerformanceResidual(error: 0, decisions: 1, betweenCurveVariance: 0),
      PerformanceResidual(error: 10, decisions: 1, betweenCurveVariance: 100),
    ])
    #expect(fit.deviation(decisions: 1, betweenCurveVariance: 0) > 0)
    #expect(throws: CalibrationError.insufficientResults) {
      try PerformanceUncertainty.fit([])
    }
  }
}
