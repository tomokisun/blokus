import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

struct PracticeSettlementTests {
  @Test(arguments: Player.allCases)
  func finishingPracticeIsScoreOnlyEvenWithSuppliedLadderEvidence(_ human: Player) throws {
    var match = Match(practice: .shared(.strongest), human: human, seed: 105)
    while !match.position.isFinished {
      try match.play(#require(match.position.legalMoves().first))
    }
    #expect(match.ratingEvidence == nil)
    let record: (LadderResult) -> Finish = { _ in
      Issue.record("A practice game tried to record a ladder result")
      return Finish(previousRating: 0, resigned: true)
    }
    match.completeSettlement(DecisionHistory(human: human), record: record)
    #expect(match.isOver)
    #expect(match.ratingEvidence == nil)
    #expect(match.finish?.previousRating == nil)
    #expect(match.finish?.resigned == false)
    let scores = try #require(match.position.finalScores)
    #expect(match.standings == scores.standings)
    #expect(match.rank(of: human) == scores.place(of: human))
    match.settle(resigning: true, record: record)
    #expect(match.finish?.resigned == false)
  }

  @Test func practiceCannotBeEncodedInTheRankedSlotOrProduceARatedResignation() {
    var match = Match(practice: .shared(.weakest), human: .yellow, seed: 289)
    #expect(throws: EncodingError.self) { try JSONEncoder().encode(match) }
    match.settle(resigning: true) { _ in
      Issue.record("Unexpected profile update")
      return Finish(previousRating: 0, resigned: true)
    }
    #expect(match.finish?.previousRating == nil)
    #expect(match.finish?.excludedFromMeasurement == nil)
    #expect(match.finish?.resigned == true)
  }
}
