import KadoRules
import Testing

struct PlacementAssistTests {
  @Test(arguments: Player.allCases)
  func aFutureSeatCanCheckItsOwnCornerWithoutChangingTheTurn(_ human: Player) throws {
    var position = Position()
    if human == .blue { try position.play(move(.monomino, 19, 0)) }
    var board = position.viewed(from: BoardPerspective(human))
    let previous = board
    let plan = try #require(board.legalMoves(for: human).first)
    let offset = Move(
      orientation: plan.orientation,
      origin: Cell(row: plan.origin.row - 1, column: plan.origin.column))
    #expect(board.canPlace(plan, for: human))
    #expect(board.violation(for: plan, as: human) == nil)
    #expect(board.assistedMove(near: offset, for: human) == plan)
    #expect(!board.isLegal(plan))
    #expect(throws: RuleViolation.self) { try board.play(plan) }
    #expect(board == previous)
  }

  @Test func assistNeverRotatesOrReachesBeyondTheEightNeighboringOrigins() {
    let position = Position()
    let opening = move(.i3, 19, 0)
    #expect(position.assistedMove(near: opening) == opening)
    #expect(position.assistedMove(near: move(.i3, 18, 1)) == opening)
    #expect(position.assistedMove(near: move(.i3, 19, -1)) == opening)
    #expect(position.assistedMove(near: move(.i3, 17, 0)) == nil)
    #expect(position.isLegal(move(.i3, 17, 0, vertical: true)))
    #expect(position.assistedMove(near: move(.i3, Int.max, Int.min)) == nil)
  }

  @Test func theNearestLegalOriginWinsWithRowMajorTiesAndNoBoardChange() throws {
    var position = Position()
    try position.play(move(.v3, 18, 0))
    for player in [Player.yellow, .red, .green] {
      try position.play(Move(orientation: Piece.monomino.initialOrientation, origin: player.start))
    }
    let before = position
    let upper = move(.monomino, 17, 1)
    let lower = move(.monomino, 18, 2)
    #expect(position.isLegal(upper))
    #expect(position.isLegal(lower))
    #expect(position.assistedMove(near: move(.monomino, 17, 2)) == upper)
    #expect(position.assistedMove(near: lower) == lower)
    #expect(position == before)
  }
}
