import CoreGraphics
import KadoRules
import Testing

@testable import Kado

struct LayoutTests {
  @Test(arguments: [2.0, 3.0])
  func eachPlacedSquareAdvancesTheNarrowestBarByAtLeastAPixel(_ scale: Double) {
    let width = 62.75
    var previous = 0.0
    for placed in 1...SeatStatus.total {
      let fill = SeatStatus.filledWidth(placed: placed, width: width, scale: scale)
      #expect((fill - previous) * scale >= 0.999)
      previous = fill
    }
    #expect(previous == width)
  }

  @Test(arguments: [CGSize(width: 375, height: 647), CGSize(width: 440, height: 860)])
  func everyReturnTargetFitsItsOriginalSlotIncludingAnEnlargedSelection(_ size: CGSize) {
    for expanded in [false, true] {
      let layout = PlayLayout(size: size, expanded: expanded)
      for piece in Piece.allCases {
        let slot = layout.slot(for: piece)
        #expect(slot.minY > layout.board.maxY + layout.controls)
        #expect(slot.maxY <= size.height - layout.bottom + 0.01)
        #expect(slot.minX >= layout.margin && slot.maxX <= size.width - layout.margin + 0.01)
        for facing in piece.orientations {
          let unit = layout.unit(for: facing, in: slot.size)
          #expect(unit * CGFloat(facing.width) <= slot.width - 5.99)
          #expect(unit * CGFloat(facing.height) <= slot.height - 5.99)
        }
      }
    }
  }

  @Test func accessibilityPromptsHaveRoomForTwoLinesAndRetainAllTrayHitAreas() {
    let layout = PlayLayout(size: CGSize(width: 375, height: 647), expanded: true)
    #expect(layout.controls >= 132)
    #expect(layout.slotHeight >= 44)
    #expect(layout.width >= 7 * 44 + layout.slotGap * 6)
    #expect(layout.side >= 280)
    #expect(layout.board.midX == 187.5)
  }

  @Test(arguments: [
    CGSize(width: 375, height: 647), CGSize(width: 402, height: 778),
    CGSize(width: 440, height: 860),
  ])
  func theBoardControlsAndAllThreeRowsFitThePortraitSafeArea(_ size: CGSize) {
    let layout = PlayLayout(size: size)
    #expect(layout.board.width == layout.board.height)
    #expect(layout.board.width >= size.width - 28)
    #expect(layout.slotHeight >= 44)
    #expect((60...100).contains(layout.controls))
    if size.height >= 750 { #expect(layout.slotHeight >= 58) }
    if size.height >= 840 { #expect(layout.slotHeight >= 68) }
    let total = layout.board.maxY + 2 * layout.gap + layout.controls + layout.tray + layout.bottom
    #expect(abs(total - size.height) < 0.01)
  }
}
