import CoreGraphics
import KadoRules

struct PlayLayout {
  let width: CGFloat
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

  static let columns = 7

  func slot(for piece: Piece) -> CGRect {
    let stride = (width + slotGap) / CGFloat(Self.columns)
    let index = Int(piece.rawValue)
    return CGRect(
      x: margin + CGFloat(index % Self.columns) * stride,
      y: board.maxY + 2 * gap + controls + CGFloat(index / Self.columns) * (slotHeight + slotGap),
      width: stride - slotGap, height: slotHeight)
  }

  func unit(for facing: Orientation, in size: CGSize, selectedArea: Bool = false) -> CGFloat {
    let fit = min(
      (size.width - 6) / CGFloat(facing.width),
      (size.height - 6) / CGFloat(facing.height))
    let trayUnit = min(size.width * 0.285, size.height * 0.247)
    return max(1, min(fit, selectedArea ? side / CGFloat(Cell.boardSize) : trayUnit))
  }

  init(size: CGSize, expanded: Bool = false) {
    let compact = size.height < 700
    margin = compact ? 10 : 13
    width = size.width - 2 * margin
    top = compact ? 3 : 5
    bottom = compact ? 8 : 12
    gap = compact ? 4 : 9
    slotGap = compact ? 4 : 6
    header = compact ? (expanded ? 70 : 60) : (expanded ? 94 : (size.height > 820 ? 80 : 74))
    let bodyHeight = size.height - top - header - bottom - 3 * gap - 2 * slotGap
    let reserve: CGFloat = expanded ? 134 : 62
    let side = min(width, bodyHeight - 3 * 44 - reserve)
    board = CGRect(x: (size.width - side) / 2, y: top + header + gap, width: side, height: side)
    let available = bodyHeight - side
    let preferredControls: CGFloat = compact ? 65 : (size.height > 820 ? 96 : 86)
    controls = min(max(reserve, preferredControls), available - 3 * 44)
    slotHeight = (available - controls) / 3
  }
}
