import KadoRules
import SwiftUI

struct TileShape: Shape {
  let contour: TileContour
  let unit: CGFloat
  let gap: CGFloat
  let radius: CGFloat

  func path(in rect: CGRect) -> Path {
    Path(contour.path(unit: unit, gap: gap, radius: radius))
  }
}

struct TileFinish: View {
  let silhouette: TileShape
  let player: Player
  var outlined = false

  var body: some View {
    let unit = silhouette.unit
    silhouette
      .fill(
        LinearGradient(
          colors: [player.highlight, player.pigment], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      )
      .overlay {
        silhouette.stroke(.black.opacity(0.09), lineWidth: max(0.4, unit * 0.035))
      }
      .overlay {
        silhouette.stroke(.white.opacity(0.36), lineWidth: max(0.55, unit * 0.065))
          .offset(y: max(0.55, unit * 0.055))
          .mask(silhouette)
      }
      .overlay {
        if outlined {
          silhouette.stroke(.white.opacity(0.98), lineWidth: min(2, unit * 0.085))
            .shadow(color: player.pigment.opacity(0.84), radius: 2)
        }
      }
      .shadow(color: .black.opacity(0.12), radius: max(0.5, unit * 0.07), y: max(0.6, unit * 0.08))
  }
}

private struct TileGeometry {
  let contour: TileContour
  let center: Cell

  init(_ orientation: Orientation) {
    contour = TileContour(orientation.cells.map { TilePoint($0.column, $0.row) })
    let x = Double(orientation.width - 1) / 2
    let y = Double(orientation.height - 1) / 2
    func distance(_ cell: Cell) -> Double {
      abs(Double(cell.row) - y) + abs(Double(cell.column) - x)
    }
    center = orientation.cells.min { distance($0) < distance($1) }!
  }

  static let all = Dictionary(
    uniqueKeysWithValues: Piece.allCases.flatMap(\.orientations).map {
      ($0, TileGeometry($0))
    })
}

struct PieceTile: View {
  let orientation: Orientation
  let player: Player
  let unit: CGFloat
  var outlined = false
  var mark = true
  var ghost: Bool?

  private var shape: TileShape {
    TileShape(
      contour: TileGeometry.all[orientation]!.contour,
      unit: unit, gap: max(0.35, unit * 0.037), radius: unit * 0.19)
  }

  private var center: Cell { TileGeometry.all[orientation]!.center }

  var body: some View {
    let tile = shape
    ZStack(alignment: .topLeading) {
      if let ghost {
        let color = ghost ? Palette.primaryText : Palette.warning
        tile.fill(color.opacity(0.28))
          .overlay {
            tile.stroke(
              color,
              style: StrokeStyle(lineWidth: 1.7, lineJoin: .round, dash: ghost ? [] : [3, 2]))
          }
        Image(systemName: ghost ? "checkmark" : "xmark")
          .font(.system(size: unit * 0.56, weight: .heavy))
          .foregroundStyle(color)
          .position(x: (CGFloat(center.column) + 0.5) * unit, y: (CGFloat(center.row) + 0.5) * unit)
      } else {
        TileFinish(silhouette: tile, player: player, outlined: outlined)
        if mark {
          Image(systemName: player.symbol)
            .font(.system(size: unit * 0.34, weight: .bold))
            .foregroundStyle(.white.opacity(player == .yellow ? 0.83 : 0.62))
            .position(
              x: (CGFloat(center.column) + 0.5) * unit, y: (CGFloat(center.row) + 0.5) * unit)
        }
      }
    }
    .frame(width: unit * CGFloat(orientation.width), height: unit * CGFloat(orientation.height))
    .accessibilityHidden(true)
  }
}

struct Emblem: View {
  let side: CGFloat

  var body: some View {
    ZStack {
      ForEach(Array([Player.yellow, .red, .green, .blue].enumerated()), id: \.offset) {
        index, player in
        TileFinish(
          silhouette: TileShape(
            contour: TileContour(TilePoint.emblem[index]),
            unit: side / 5, gap: side / 300, radius: side / 20), player: player)
      }
    }
    .frame(width: side, height: side)
    .accessibilityHidden(true)
  }
}

struct ColorMark: View {
  let player: Player
  var size: CGFloat = 16

  var body: some View {
    Image(systemName: player.symbol)
      .resizable().scaledToFit()
      .frame(width: size, height: size)
      .foregroundStyle(
        LinearGradient(
          colors: [player.highlight, player.pigment], startPoint: .top, endPoint: .bottom)
      )
      .accessibilityHidden(true)
  }
}
