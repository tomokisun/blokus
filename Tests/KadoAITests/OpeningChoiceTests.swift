import KadoRules
import Testing

@testable import KadoAI

struct OpeningChoiceTests {
  @Test func eachColourSamplesOnlyItsOwnFirstPlacement() throws {
    var position = Position()
    for ply in 0...8 {
      #expect(!OpeningChoice.leader.samples(position))
      #expect(OpeningChoice.d1.samples(position) == (ply < 4))
      try position.play(#require(position.legalMoves().first))
    }
  }

  @Test func anUnsupportedOutlierCannotExcludeTheSupportedLeaders() {
    let children: [OpeningChoice.Child] = [
      .init(index: 1, visits: 409, q: 1),
      .init(index: 4, visits: 410, q: 0.25),
      .init(index: 7, visits: 1480, q: 0.249),
      .init(index: 12, visits: 1797, q: 0.50),
    ]
    let draws = (0..<512).compactMap { OpeningChoice.pick(children, winner: -1, seed: UInt64($0)) }
    #expect(Set(draws) == [4, 12])
    #expect(draws.count == 512)
    #expect(OpeningChoice.pick(Array(children.dropFirst()), winner: 12, seed: 0) == 12)
  }

  @Test func aSeedSelectsInLegalOrderExactlyAsInTheReferenceDraw() {
    let children: [OpeningChoice.Child] = [
      .init(index: 5, visits: 2048, q: 0.5),
      .init(index: 9, visits: 1024, q: 0.5),
      .init(index: 12, visits: 1024, q: 0.375),
    ]
    let first = (0..<16).map { OpeningChoice.pick(children, winner: -1, seed: UInt64($0)) }
    #expect(first == [12, 9, 5, 5, 5, 9, 9, 9, 9, 5, 12, 5, 5, 9, 5, 5])
  }
}
