import CoreGraphics
import Testing

@testable import Kado

struct LayoutTests {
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
