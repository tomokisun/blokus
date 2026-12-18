import KadoRules
import SwiftUI

struct TurnableTile: View {
  let pose: PiecePose
  let player: Player
  let unit: CGFloat
  var mark = false
  var ghost: Bool?
  var showBadge = false
  var planned = false
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    let facing = pose.facing
    Group {
      if reduced {
        tile(facing)
          .id(pose)
          .transition(.opacity)
      } else {
        tile(pose.source)
          .rotation3DEffect(
            .degrees(180 * Double(pose.horizontalFlips)), axis: (0, 1, 0), perspective: 0.28
          )
          .rotation3DEffect(
            .degrees(180 * Double(pose.verticalFlips)), axis: (1, 0, 0), perspective: 0.28
          )
          .rotationEffect(.degrees(90 * Double(pose.quarterTurns)))
      }
    }
    .frame(width: unit * CGFloat(facing.width), height: unit * CGFloat(facing.height))
    .overlay(alignment: .topLeading) {
      if let ghost, showBadge, let center = TileGeometry.all[facing]?.center {
        PlacementBadge(
          player: player, valid: ghost, size: max(16, min(30, unit * 0.87)), planned: planned
        )
        .position(x: (CGFloat(center.column) + 0.5) * unit, y: (CGFloat(center.row) + 0.5) * unit)
        .accessibilityHidden(true)
      }
    }
    .animation(Motion.turn.animation(reduced: reduced), value: pose)
    .accessibilityHidden(true)
  }

  private func tile(_ orientation: Orientation) -> some View {
    let renderUnit = max(unit, 20)
    return PieceTile(
      orientation: orientation, player: player, unit: renderUnit,
      mark: mark, ghost: ghost, showBadge: false, planned: planned
    )
    .fixedSize()
    .scaleEffect(unit / renderUnit)
    .frame(width: unit * CGFloat(orientation.width), height: unit * CGFloat(orientation.height))
    .animation(Motion.dissolve.animation, value: ghost)
  }
}
