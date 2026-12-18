import CoreGraphics

struct PlayLayout {
  let margin: CGFloat
  let top: CGFloat
  let gap: CGFloat
  let header: CGFloat
  let slotHeight: CGFloat
  let slotGap: CGFloat
  let bottom: CGFloat
  let controls: CGFloat
  let board: CGRect

  var side: CGFloat { board.width }
  var tray: CGFloat { slotHeight * 3 + slotGap * 2 }

  init(size: CGSize) {
    let compact = size.height < 700
    margin = compact ? 10 : 13
    top = compact ? 3 : 5
    bottom = compact ? 8 : 12
    gap = compact ? 4 : 9
    slotGap = compact ? 4 : 6
    header = compact ? 60 : (size.height > 820 ? 80 : 74)
    let side = min(size.width - 2 * margin, size.height * 0.56)
    board = CGRect(x: (size.width - side) / 2, y: top + header + gap, width: side, height: side)
    let available = size.height - top - header - side - bottom - 3 * gap - 2 * slotGap
    let preferredControls: CGFloat = compact ? 65 : (size.height > 820 ? 96 : 86)
    controls = min(preferredControls, available - 3 * 44)
    slotHeight = (available - controls) / 3
  }
}
