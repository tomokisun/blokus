import KadoRules
import Testing

@testable import KadoAI
@testable import KadoMatchmaking

struct ChoiceProfileTests {
  private func decisions(alternative: Int, forecast: Double? = 0) throws -> [MoveAnalysis] {
    let move = try #require(Position().legalMoves().first)
    let values = (0..<64).map(Double.init)
    return (0..<12).map { turn in
      MoveAnalysis(
        player: .blue, move: move, piecesPlaced: turn, values: values,
        chosen: turn < 3 ? 63 : alternative, forecastPercentile: forecast)
    }
  }

  @Test func incompleteGamesWithoutAnOpeningOrForecastStayOnTheReferenceCurves() throws {
    let game = try decisions(alternative: 58)
    #expect(GameQuality(Array(game.prefix(5)))?.choices == nil)
    #expect(GameQuality(Array(game.dropFirst(3)))?.choices == nil)
    #expect(GameQuality(try decisions(alternative: 58, forecast: nil))?.choices == nil)
  }

  @Test func onlyCompetitiveAlternativesContributeToWiderSearchEvidence() throws {
    let inside = try decisions(alternative: 32)
    let outside = try decisions(alternative: 31)
    let signatures = try #require(GameQuality(inside)?.choices)
    let unlikely = try #require(GameQuality(outside)?.choices)
    #expect(signatures[3] == 1)
    #expect(signatures[4] == 1)
    #expect(signatures[5] == 1)
    for i in 3..<8 { #expect(unlikely[i] == 0) }
    #expect(GameQuality(inside + inside)?.choices == signatures)
    #expect(GameQuality(inside.reversed())?.choices == signatures)
  }
}
