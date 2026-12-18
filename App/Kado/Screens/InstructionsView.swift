import KadoRules
import SwiftUI

struct InstructionsView: View {
  let human: Player
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    GeometryReader { proxy in
      let compact = proxy.size.height < 660 && !size.isAccessibilitySize
      ScrollView {
        VStack(spacing: compact ? 8 : 12) {
          card(.start, Words.lessonStart, Words.startBody, compact: compact)
          card(.corner, Words.lessonCorner, Words.cornerBody, compact: compact)
          card(.edge, Words.lessonEdge, Words.edgeBody, compact: compact)
          card(.others, Words.lessonOthers, Words.othersBody, compact: compact)
          card(.score, Words.lessonScore, Words.scoreBody, compact: compact)
          controls
        }
        .padding(compact ? 12 : Spacing.regular)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(Palette.paper)
    .navigationTitle(Words.instructions)
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(Words.placingHelp).font(.headline.bold()).accessibilityAddTraits(.isHeader)
      help("hand.draw", Words.dragHelp)
      help("hand.tap", Words.tapHelp)
      help("rotate.right", Words.rotateHelp)
      help("arrow.left.and.right.righttriangle.left.righttriangle.right", Words.flipHelp)
      help("scope", Words.scopeHelp)
      help("plus.magnifyingglass", Words.zoomHelp)
      help("clock", Words.planningHelp)
      help("forward.fill", Words.thinkingHelp)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(Spacing.regular)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22))
  }

  private func help(_ symbol: String, _ instruction: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 14) {
      Image(systemName: symbol).frame(minWidth: 24)
        .foregroundStyle(Palette.primaryText).accessibilityHidden(true)
      Text(instruction).font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func card(_ example: Example, _ title: String, _ description: String, compact: Bool)
    -> some View
  {
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
      : AnyLayout(HStackLayout(alignment: .center, spacing: compact ? 12 : 16))
    return layout {
      ExampleBoard(human: human, example: example, unit: compact ? 14 : 18)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: compact ? 3 : 6) {
        Text(title).font(compact ? .subheadline.bold() : .headline.bold())
        Text(description).font(compact ? .footnote : .subheadline).lineSpacing(compact ? 1 : 2)
          .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, compact ? 12 : Spacing.regular)
    .padding(.vertical, compact ? 10 : Spacing.regular)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22))
    .accessibilityElement(children: .combine)
  }
}

private enum Example { case start, corner, edge, others, score }

private struct ExampleBoard: View {
  let human: Player
  let example: Example
  let unit: CGFloat

  var body: some View {
    ZStack(alignment: .topLeading) {
      MiniGrid()
        .stroke(Palette.grid, lineWidth: 0.65)
        .background(Palette.board)
      switch example {
      case .start:
        tile(.v3, at: 2, 0)
        RoundedRectangle(cornerRadius: 3)
          .stroke(.white, lineWidth: 1.5).frame(width: unit * 0.72, height: unit * 0.72)
          .offset(x: unit * 0.14, y: unit * 3.14)
      case .corner:
        tile(.o4, at: 2, 0)
        tile(.v3, at: 0, 2)
        Circle().fill(.white).stroke(human.accent, lineWidth: 1.8)
          .frame(width: 10, height: 10).position(x: unit * 2, y: unit * 2)
      case .edge, .others:
        tile(.o4, at: 2, 0)
        tile(.v3, at: 1, 2, player: example == .edge ? human : human.next.next)
        Image(systemName: example == .edge ? "xmark.circle.fill" : "checkmark.circle.fill")
          .font(.system(size: 19, weight: .bold))
          .symbolRenderingMode(.palette)
          .foregroundStyle(.white, example == .edge ? Palette.warning : Palette.gain)
          .position(x: unit * 2, y: unit * 2.5)
      case .score:
        tile(.t4, at: 0, 0)
        Text(-4, format: .number).font(.title3.bold()).foregroundStyle(Palette.ink)
          .position(x: unit * 2.5, y: unit * 3)
      }
    }
    .frame(width: 4 * unit, height: 4 * unit)
    .clipShape(RoundedRectangle(cornerRadius: 7))
  }

  private func tile(_ piece: Piece, at row: Int, _ column: Int, player: Player? = nil) -> some View
  {
    PieceTile(orientation: piece.initialOrientation, player: player ?? human, unit: unit)
      .offset(x: CGFloat(column) * unit, y: CGFloat(row) * unit)
  }
}

private struct MiniGrid: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    for index in 1...3 {
      let offset = CGFloat(index) * rect.width / 4
      path.move(to: CGPoint(x: offset, y: 0))
      path.addLine(to: CGPoint(x: offset, y: rect.height))
      path.move(to: CGPoint(x: 0, y: offset))
      path.addLine(to: CGPoint(x: rect.width, y: offset))
    }
    return path
  }
}
