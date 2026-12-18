import CoreGraphics
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct DropTests {
  private func bottomRow() throws -> Match {
    var match = Match(table: PlayerProfile().nextTable, seed: 714709)
    let sequence: [(Piece, Int, Int, Int)] = [
      (.i5, 0, 19, 0), (.z5, 3, 0, 0), (.n5, 4, 0, 16), (.i4, 0, 19, 16),
      (.i4, 0, 18, 5), (.l4, 4, 3, 0), (.l4, 4, 2, 14), (.v5, 3, 16, 13),
    ]
    for (piece, facing, row, column) in sequence {
      try match.play(
        Move(orientation: piece.orientations[facing], origin: Cell(row: row, column: column)))
    }
    return match
  }

  @Test(arguments: [355, 414])
  func slidingTheSelectedDominoBelowTheBoardCannotPlaceIt(_ width: Int) throws {
    let board = CGRect(
      x: width == 355 ? 10 : 13, y: width == 355 ? 87 : 156, width: CGFloat(width),
      height: CGFloat(width))
    let match = try bottomRow()
    let model = GameModel(store: .temporary, archive: Archive(match: match))
    model.play()
    let draft = PlacementModel()
    let shape = Piece.domino.initialOrientation
    let strip = CGPoint(x: board.midX, y: board.maxY + 30)
    let start = CGPoint(x: strip.x - 40, y: strip.y)
    draft.select(.domino, in: match.position)
    draft.cycle(match.options, side: board.width)
    for finger in [start, strip] {
      draft.drag(
        facing: shape, source: strip, finger: finger, board: board, position: match.position)
      #expect(draft.preview == nil)
    }
    draft.drop(at: strip, board: board, to: model)
    #expect(model.match?.history == match.history)
    #expect(draft.lift?.returning == true)
    draft.returned()
    let target = CGPoint(x: strip.x, y: board.maxY - board.height / 40)
    draft.drag(facing: shape, source: strip, finger: target, board: board, position: match.position)
    let visible = try #require(draft.preview)
    #expect(visible.origin == Cell(row: 19, column: 9))
    draft.drop(at: target, board: board, to: model)
    #expect(model.match?.history.last?.move == visible)
    model.home()
  }

  @Test(arguments: [355, 414], [1.0, 2.5])
  func theWholeStartSquareAndItsCenterAcceptTheDisplayedMonomino(_ width: Int, _ zoom: Double)
    throws
  {
    let side = CGFloat(width)
    let bottom = CGPoint(x: 0, y: side)
    let viewport = BoardViewport().zoomed(to: zoom, around: bottom, now: bottom, side: side)
    let geometry = DragGeometry(viewport: viewport, side: side)
    let expected = Move(orientation: Piece.monomino.initialOrientation, origin: Player.blue.start)
    let frame = viewport.frame(of: expected, side: side)
    for i in 0...1000 {
      let point = CGPoint(x: frame.midX, y: frame.minY + CGFloat(i) * frame.height / 1000)
      try #require(geometry.proposal(at: point, facing: expected.orientation) == expected)
    }
    let board = CGRect(x: 10, y: 60, width: side, height: side)
    let target = CGPoint(x: board.minX + frame.midX, y: board.minY + frame.midY)
    let model = GameModel(store: .temporary)
    model.play()
    let draft = PlacementModel()
    draft.viewport = viewport
    draft.drag(
      facing: expected.orientation, source: .zero, finger: target, board: board,
      position: Position())
    #expect(draft.preview == expected)
    draft.drop(at: target, board: board, to: model)
    #expect(model.match?.history.first?.move == expected)
    model.home()
  }

  @Test func liftTapersToZeroWithoutAJumpOnTheBottomRow() {
    let geometry = DragGeometry(viewport: BoardViewport(), side: 355)
    let facing = Piece.monomino.initialOrientation
    var previous = CGFloat.zero
    for step in 0...3550 {
      let finger = CGPoint(x: 64, y: CGFloat(step) / 10)
      let center = geometry.liftedCenter(at: finger, facing: facing)
      if step > 0 {
        #expect(center.y >= previous)
        #expect(center.y - previous < 0.2)
      }
      if finger.y >= geometry.side - geometry.unit { #expect(center.y == finger.y) }
      previous = center.y
    }
  }

  @Test(arguments: [280, 355, 414])
  func aCoveredTopOrBottomPieceHasARemoteLoupeEvenAtMaximumZoom(_ width: Int) throws {
    let side = CGFloat(width)
    for scale in [1.0, 2.5] {
      for y in [0.0, side] {
        for x in [0.0, side / 2, side] {
          let point = CGPoint(x: x, y: y)
          let view = BoardViewport().zoomed(to: scale, around: point, now: point, side: side)
          let geometry = DragGeometry(viewport: view, side: side)
          for facing in Piece.allCases.flatMap(\.orientations) {
            let move = try #require(geometry.proposal(at: point, facing: facing))
            let tile = view.frame(of: move, side: side)
            let loupe = try #require(geometry.loupe(for: move, avoiding: point))
            #expect(CGRect(x: 0, y: 0, width: side, height: side).contains(loupe.frame))
            #expect(loupe.frame.intersects(tile) == false)
            #expect(loupe.frame.insetBy(dx: -35, dy: -35).contains(point) == false)
          }
        }
      }
    }
  }

  @Test(arguments: [355, 414])
  func crossingInteriorRowsDoesNotToggleTheLoupeAtEveryGridLine(_ width: Int) throws {
    let side = CGFloat(width)
    for scale in [1.0, 1.75, 2.5] {
      let center = CGPoint(x: side / 2, y: side / 2)
      let viewport = BoardViewport().zoomed(to: scale, around: center, now: center, side: side)
      let geometry = DragGeometry(viewport: viewport, side: side)
      for height in 1...5 {
        let facing = try #require(
          Piece.allCases.flatMap(\.orientations).first { $0.height == height })
        var transitions = 0
        var magnified = true
        for row in 0...width {
          let finger = CGPoint(x: center.x, y: CGFloat(row))
          let move = try #require(geometry.proposal(at: finger, facing: facing))
          let visible = geometry.loupe(for: move, avoiding: finger) != nil
          if visible != magnified { transitions += 1 }
          magnified = visible
        }
        #expect(transitions <= 2)
        #expect(magnified)
        if scale == 1 { #expect(transitions == 2) }
      }
    }
  }

  @Test func exitingTheBoardOrChangingTheTargetOnReleaseRejectsTheDrop() {
    let board = CGRect(x: 10, y: 52, width: 355, height: 355)
    let corner = CGPoint(x: 18, y: 399)
    let model = GameModel(store: .temporary)
    model.play()
    for end in [CGPoint(x: 18, y: 407.1), CGPoint(x: 180, y: 175)] {
      let draft = PlacementModel()
      draft.drag(
        facing: Piece.monomino.initialOrientation, source: .zero, finger: corner,
        board: board, position: Position())
      draft.drop(at: end, board: board, to: model)
      #expect(draft.lift?.returning == true)
      #expect(model.match?.history.isEmpty == true)
    }
  }
}
