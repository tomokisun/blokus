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
    top = compact ? 3 : 6
    bottom = compact ? 9 : 7
    gap = compact ? 5 : 10
    slotGap = compact ? 4 : 5
    header = compact ? 57 : 66
    let side = min(size.width - 2 * margin, size.height * 0.56)
    board = CGRect(x: (size.width - side) / 2, y: top + header + gap, width: side, height: side)
    let available = size.height - top - header - side - bottom - 3 * gap - 2 * slotGap
    slotHeight = min((side - 6 * slotGap) / 7, (available - (compact ? 62 : 84)) / 3)
    controls = available - slotHeight * 3
  }
}
