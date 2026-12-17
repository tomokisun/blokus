import Testing

@testable import KadoRules

struct ScoringTests {
  @Test(arguments: [
    ([Piece.o4, .t4], -8),
    ([.v3, .o4, .t4, .l4, .z4, .x5], -24),
    ([.i3, .i4, .l4, .z4, .p5], -20),
  ])
  func everyUnplayedSquareCostsOnePoint(_ example: ([Piece], Int)) {
    var inventory = Inventory()
    #expect(inventory.score == -89)
    for piece in Piece.allCases where !example.0.contains(piece) { inventory.use(piece) }
    #expect(inventory.score == example.1)
    #expect(inventory.squaresLeft == -example.1)
    #expect(Set(inventory.remaining) == Set(example.0))
  }

  @Test(arguments: Piece.allCases)
  func finishingAwardsFifteenWithFiveExtraOnlyForTheMonomino(_ last: Piece) {
    var inventory = Inventory()
    for piece in Piece.allCases where piece != last { inventory.use(piece) }
    #expect(inventory.score == -last.size)
    inventory.use(last)
    #expect(inventory.lastPiece == last)
    #expect(inventory.piecesLeft == 0)
    #expect(inventory.score == (last == .monomino ? 20 : 15))
  }

  @Test func equalScoresShareTheRankAndOnlyStrictlyBetterScoresCountAhead() {
    let scores = Scores(blue: -8, yellow: -24, red: -8, green: -20)
    #expect(scores.pairwisePoints(for: .blue, against: .red) == 0.5)
    #expect(scores.pairwisePoints(for: .blue, against: .yellow) == 1)
    #expect(scores.pairwisePoints(for: .yellow, against: .green) == 0)
    #expect(scores.place(of: .blue) == .first)
    #expect(scores.place(of: .red) == .first)
    #expect(scores.place(of: .green) == .third)
    #expect(scores.place(of: .yellow) == .fourth)
    #expect(scores.standings == [.blue, .red, .green, .yellow])
    let tie = Scores(blue: 15, yellow: 15, red: 15, green: 15)
    #expect(Player.allCases.allSatisfy { tie.place(of: $0) == .first })
  }
}
