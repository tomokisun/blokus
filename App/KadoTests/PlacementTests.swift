import CoreGraphics
import KadoRules
import Testing

@testable import Kado

@MainActor
struct PlacementTests {
  @Test func aSecondTouchCannotChangeThePoseOrLocationOfALiveDrag() {
    let model = PlacementModel()
    let board = CGRect(x: 10, y: 80, width: 360, height: 360)
    let position = Position()
    let facing = Piece.l4.initialOrientation
    model.drag(
      facing: facing, source: .zero, finger: CGPoint(x: 19, y: 431), board: board,
      position: position)
    let point = model.trace.point
    let proposal = model.preview
    model.select(.domino, in: position)
    model.rotate(in: position)
    model.flip(in: position)
    model.cycle(PlayOptions(position), side: board.width)
    model.drag(
      facing: Piece.v5.initialOrientation, source: .zero, finger: CGPoint(x: 160, y: 290),
      board: board, position: position)
    #expect(model.isDragging)
    #expect(model.selected == facing)
    #expect(model.trace.point == point)
    #expect(model.preview == proposal)
  }

  @Test func edgeTravelMatchesAtSixtyAndOneHundredTwentyHertzAndNeverJumpsAfterAStall() {
    let point = CGPoint(x: 0, y: 180)
    let base = BoardViewport().zoomed(to: 2.5, around: point, now: point, side: 360)
      .panned(by: CGPoint(x: -360, y: 0), side: 360)
    let half = base.following(point, side: 360, elapsed: 1.0 / 120)
    let whole = base.following(point, side: 360, elapsed: 1.0 / 60)
    #expect(whole == half.following(point, side: 360, elapsed: 1.0 / 120))
    #expect(base.following(point, side: 360, elapsed: 0.5).offset.x - base.offset.x == 8)
  }

  @Test func openingAdviceSeparatesTheImpossibleCrossFromShapesThatJustNeedTurning() {
    let options = PlayOptions(Position())
    #expect(options.fit(of: Piece.x5.initialOrientation) == .cannotStart)
    #expect(options.fit(of: Piece.t4.initialOrientation) == .turn)
    #expect(options.fit(of: Piece.monomino.initialOrientation) == .ready)
    #expect(Piece.allCases.count(where: options.contains) == 20)
    #expect(Piece.allCases.reduce(0) { $0 + options[$1].count } == 58)
    for piece in Piece.allCases {
      for facing in piece.orientations {
        let usable = options[piece].contains { $0.orientation == facing }
        #expect((options.fit(of: facing) == .ready) == usable)
      }
    }
  }

  @Test func tappingRotatingAndNudgingKeepTheGhostUntilExplicitConfirmation() throws {
    let model = GameModel(store: .temporary)
    let draft = PlacementModel()
    let position = Position()
    model.play()
    draft.select(.domino, in: position)
    draft.target(Cell(row: 18, column: 2), in: position)
    #expect(draft.preview?.origin == Player.blue.start)
    draft.rotate(in: position)
    let turned = try #require(draft.preview)
    #expect(turned.orientation.height == 2)
    #expect(position.isLegal(turned))
    draft.step(.right)
    #expect(draft.preview?.origin.column == 1)
    #expect(model.match?.history.isEmpty == true)
    draft.commit(to: model, side: 360)
    #expect(draft.rejections == 1)
    draft.step(.left)
    draft.commit(to: model, side: 360)
    model.home()
    #expect(draft.preview == nil)
    #expect(model.match?.history.first?.move == turned)
  }

  @Test func aLiftClearsOutsideTheBoardAndRejectsWithoutMutatingTheGame() {
    let model = GameModel(store: .temporary)
    model.play()
    let draft = PlacementModel()
    let board = CGRect(x: 10, y: 80, width: 360, height: 360)
    let source = CGPoint(x: 68, y: 550)
    let finger = CGPoint(x: 18, y: 431)
    for point in [finger, source] {
      draft.drag(
        facing: Piece.i3.initialOrientation, source: source, finger: point,
        board: board, position: Position())
      if point == finger {
        #expect(draft.preview?.origin == Player.blue.start)
        let preview = draft.viewport.frame(of: draft.preview!, side: board.width)
        #expect(preview.maxY + board.minY == board.maxY)
      }
    }
    #expect(draft.preview == nil)
    draft.commit(to: model, side: 360)
    #expect(draft.lift?.returning == true)
    draft.returned()
    #expect(draft.lift == nil)
    #expect(model.match?.history.isEmpty == true)
  }

  @Test func aLiftKeepsEveryFacingAndItsBadgeOnScreenEvenAtMaximumZoom() throws {
    let side: CGFloat = 355
    let anchor = CGPoint(x: 73, y: 246)
    let zoom = BoardViewport().zoomed(to: 2.5, around: anchor, now: anchor, side: side)
    for viewport in [BoardViewport(), zoom] {
      let geometry = DragGeometry(viewport: viewport, side: side)
      for facing in Piece.allCases.flatMap(\.orientations) {
        for x in [0, side / 2, side] {
          for y in [0, side / 2, side] {
            let finger = CGPoint(x: x, y: y)
            let move = try #require(geometry.proposal(at: finger, facing: facing))
            #expect(move.orientation == facing)
            #expect(viewport.shows(move, side: side))
            let badge = geometry.badge(for: move, avoiding: finger)
            #expect(hypot(badge.x - x, badge.y - y) >= 46)
            #expect((13...side - 13).contains(badge.x))
            #expect((13...side - 13).contains(badge.y))
          }
        }
      }
    }
  }

  @Test func theIndicatorStaysBesideTheTopRowPieceWhenThereIsNoRoomAboveIt() throws {
    let geometry = DragGeometry(viewport: BoardViewport(), side: 355)
    for y in 0...75 {
      let finger = CGPoint(x: 301, y: y)
      let move = try #require(
        geometry.proposal(at: finger, facing: Piece.monomino.initialOrientation))
      let frame = geometry.viewport.frame(of: move, side: geometry.side)
      let indicator = geometry.badge(for: move, avoiding: finger)
      #expect(hypot(indicator.x - finger.x, indicator.y - finger.y) >= 46)
      #expect(hypot(indicator.x - frame.midX, indicator.y - frame.midY) <= 52)
    }
  }

  @Test func crossingInvalidCellsIsSilentAndEachDeliberateNudgeGetsOneTick() {
    let position = Position()
    let draft = PlacementModel()
    draft.select(.monomino, in: position)
    for column in 0..<Cell.boardSize {
      draft.target(Cell(row: 10, column: column), in: position)
    }
    #expect(draft.snaps == 0)
    draft.target(Cell(row: 18, column: 1), in: position)
    draft.target(Player.blue.start, in: position)
    #expect(draft.snaps == 1)
    draft.step(.right)
    draft.step(.left)
    draft.step(.left)
    #expect(draft.snaps == 3)
  }

  @Test func zoomPreservesTheFocalCellAndEdgePanningStopsAtTheBoardLimits() {
    let view = BoardViewport()
    let point = CGPoint(x: 122, y: 119)
    var zoom = view.zoomed(to: 4, around: point, now: point, side: 360)
    #expect(zoom.scale == 2.5)
    #expect(zoom.cell(at: point, side: 360) == view.cell(at: point, side: 360))
    let before = zoom.offset
    zoom = zoom.following(.init(x: 358, y: 140), side: 360)
    #expect(zoom.offset.x < before.x)
    zoom = zoom.panned(by: .init(x: 1000, y: -1000), side: 360)
    #expect(zoom.offset == CGPoint(x: 0, y: -540))
    #expect(zoom.zoomed(to: 1, around: point, now: point, side: 360) == view)
  }

  @Test func accessibleCyclingVisitsEveryLegalOrientationAndWrapsBothWays() throws {
    let position = Position()
    let draft = PlacementModel()
    draft.select(.l5, in: position)
    let choices = position.legalMoves().filter { $0.piece == .l5 }
    let options = PlayOptions(position)
    var visited: [Move] = []
    for index in choices.indices {
      draft.cycle(options, side: 360)
      let move = try #require(draft.preview)
      visited.append(move)
      #expect(draft.candidate?.number == index + 1)
    }
    #expect(Set(visited) == Set(choices))
    draft.cycle(options, side: 360)
    #expect(draft.preview == visited.first)
    draft.cycle(options, side: 360, forward: false)
    #expect(draft.preview == visited.last)
    draft.step(.right)
    #expect(draft.candidate == nil)
  }

  @Test func theLocatorStartsWithTheChosenFacingAndAnnouncesEachNecessaryTurn() throws {
    let position = Position()
    let options = PlayOptions(position)
    let draft = PlacementModel()
    draft.select(.domino, in: position)
    draft.rotate(in: position)
    let facing = try #require(draft.selected)
    draft.cycle(options, side: 360)
    #expect(draft.preview?.orientation == facing)
    #expect(draft.candidate?.turned == false)
    draft.cycle(options, side: 360)
    #expect(draft.preview?.orientation != facing)
    #expect(draft.candidate?.turned == true)
  }

  @Test func holdingAGhostAtTheViewportEdgePansWithoutCommittingOrLosingTheGrabOffset() throws {
    let draft = PlacementModel()
    let position = Position()
    let board = CGRect(x: 12, y: 68, width: 360, height: 360)
    let anchor = CGPoint(x: 0, y: 360)
    draft.viewport = draft.viewport.zoomed(to: 2.5, around: anchor, now: anchor, side: 360)
    draft.select(.domino, in: position)
    draft.target(Player.blue.start, in: position)
    draft.beginPreviewDrag(at: .init(x: 64, y: 338), side: board.width)
    #expect(draft.movingPreview)
    draft.dragPreview(to: .init(x: 354, y: 338), side: board.width, position: position)
    let before = try #require(draft.preview)
    for _ in 0..<18 { draft.followEdge(board: board, position: position) }
    let after = try #require(draft.preview)
    #expect(after.origin.column > before.origin.column)
    #expect(after.origin.row == before.origin.row)
    #expect(after.orientation == before.orientation)
    #expect(draft.viewport.offset.x < 0)
    draft.endPreviewDrag()
    #expect(draft.followingTouch == false)
    #expect(draft.preview == after)
  }

  @Test func aPartlyHiddenPreviewMustBeRevealedBeforeASeparateConfirmation() throws {
    let position = Position()
    let model = GameModel(store: .temporary)
    model.play()
    let draft = PlacementModel()
    draft.select(.i5, in: position)
    draft.target(Player.blue.start, in: position)
    let anchor = CGPoint(x: 360, y: 0)
    draft.viewport = draft.viewport.zoomed(to: 2.5, around: anchor, now: anchor, side: 360)
    #expect(draft.needsReveal(side: 360))
    draft.commit(to: model, side: 360)
    #expect(model.match?.history.isEmpty == true)
    #expect(draft.needsReveal(side: 360) == false)
    draft.viewport = draft.viewport.panned(by: .init(x: -3, y: 0), side: 360)
    #expect(draft.needsReveal(side: 360))
    draft.commit(to: model, side: 360)
    #expect(model.match?.history.isEmpty == true)
    draft.commit(to: model, side: 360)
    #expect(model.match?.history.count == 1)
    model.home()
  }
}
