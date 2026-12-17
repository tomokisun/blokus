import CoreGraphics
import Testing

@testable import Kado

struct LayoutTests {
  @Test(arguments: [
    CGSize(width: 375, height: 647), CGSize(width: 402, height: 778),
    CGSize(width: 440, height: 860),
  ])
  func theBoardControlsAndAllThreeRowsFitThePortraitSafeArea(_ size: CGSize) {
    let layout = PlayLayout(size: size)
    #expect(layout.board.width == layout.board.height)
    #expect(layout.board.width >= size.width - 28)
    #expect(layout.slotHeight >= 44)
    #expect(layout.controls >= 60)
    let total = layout.board.maxY + 2 * layout.gap + layout.controls + layout.tray + layout.bottom
    #expect(abs(total - size.height) < 0.01)
  }
}
