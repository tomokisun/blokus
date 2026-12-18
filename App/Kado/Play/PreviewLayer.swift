import KadoRules
import SwiftUI

extension Match {
  func contacts(at move: Move) -> Set<Cell> {
    guard board.canPlace(move, for: human) else { return [] }
    var vertices = Set<Cell>()
    for cell in move.cells {
      for neighbor in cell.neighbors
      where cell.column != neighbor.column && cell.row != neighbor.row
        && humanState.cells.contains(neighbor)
      {
        vertices.insert(
          Cell(row: max(neighbor.row, cell.row), column: max(neighbor.column, cell.column)))
      }
    }
    return vertices
  }
}

struct PreviewLayer: View {
  let draft: PlacementModel
  let match: Match
  let unit: CGFloat
  let planning: Bool
  private let material = BoardMaterial()
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    ZStack(alignment: .topLeading) {
      if let move = draft.preview {
        TurnableTile(
          pose: draft.pose(for: move.orientation), player: match.human, unit: unit,
          ghost: match.board.canPlace(move, for: match.human), showBadge: !draft.followingTouch,
          planned: planning
        )
        .offset(x: CGFloat(move.origin.column) * unit, y: CGFloat(move.origin.row) * unit)
        .animation(reduced ? nil : Motion.magnet.animation, value: move.origin)
        .id(reduced ? move.origin : nil)
        .transition(.opacity)
        ForEach(Array(match.contacts(at: move)), id: \.self) { corner in
          CornerContact(player: match.human, unit: unit)
            .offset(
              x: (CGFloat(corner.column) - 0.255) * unit, y: (CGFloat(corner.row) - 0.255) * unit
            )
            .transition(.opacity)
        }
      } else if let lost = draft.blocked {
        ReleasedPlan(move: lost, human: match.human, unit: unit)
          .offset(x: CGFloat(lost.origin.column) * unit, y: CGFloat(lost.origin.row) * unit)
      }
    }
    .frame(width: 20 * unit, height: 20 * unit, alignment: .topLeading)
    .task(id: draft.selected) {
      if let facing = draft.selected {
        _ = material.artwork.image(facing, for: match.human, finish: material.finish)
      }
    }
    .animation(Motion.dissolve.animation, value: draft.preview)
    .animation(Motion.dissolve.animation, value: planning)
    .accessibilityHidden(true)
  }
}

private struct CornerContact: View {
  let player: Player
  let unit: CGFloat
  @State private var joined = false
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    Circle()
      .fill(.white)
      .strokeBorder(player.badge, lineWidth: max(1.4, unit * 0.08))
      .frame(width: unit * 0.51, height: unit * 0.51)
      .shadow(color: player.pigment.opacity(0.75), radius: unit * 0.18)
      .scaleEffect(joined || reduced ? 1 : 0.6)
      .animation(Motion.lift.animation(reduced: reduced), value: joined)
      .onAppear { joined = true }
  }
}

private struct ReleasedPlan: View {
  let move: Move
  let human: Player
  let unit: CGFloat
  @State private var released = false
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    PieceTile(
      orientation: move.orientation, player: human, unit: unit, ghost: false, showBadge: false,
      planned: true
    )
    .scaleEffect(released && !reduced ? 0.86 : 1)
    .opacity(released ? 0 : 0.75)
    .task {
      withAnimation(Motion.travel.animation(reduced: reduced)) { released = true }
    }
  }
}
