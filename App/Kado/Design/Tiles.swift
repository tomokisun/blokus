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

struct TileGeometry {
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
  var showBadge = true
  var planned = false
  @Environment(\.colorSchemeContrast) private var contrast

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
        let color = ghost ? player.accent : Palette.warning
        tile.fill((ghost ? player.pigment : color).opacity(ghost ? (planned ? 0.30 : 0.50) : 0.55))
          .overlay { tile.stroke(.black.opacity(0.85), lineWidth: 3.5) }
          .overlay { tile.stroke(.white, lineWidth: 2.5) }
          .overlay {
            tile.stroke(
              color,
              style: StrokeStyle(
                lineWidth: 1.6, lineJoin: .round, dash: ghost ? (planned ? [6, 3] : []) : [3, 2]))
          }
        if showBadge {
          PlacementBadge(
            player: player, valid: ghost, size: max(16, min(30, unit * 0.87)), planned: planned
          )
          .position(
            x: (CGFloat(center.column) + 0.5) * unit, y: (CGFloat(center.row) + 0.5) * unit)
        }
      } else {
        TileFinish(silhouette: tile, player: player, outlined: outlined)
        if mark {
          let strong = contrast == .increased
          let size = min(unit * 0.65, max(strong ? 10 : 8, unit * (strong ? 0.5 : 0.43)))
          Image(systemName: player.symbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Color(rgb: 0x09192b))
            .background {
              Image(systemName: player.symbol)
                .font(.system(size: size + (strong ? 3 : 1.6), weight: .bold))
                .foregroundStyle(.white.opacity(strong ? 1 : 0.80))
            }
            .position(
              x: (CGFloat(center.column) + 0.5) * unit, y: (CGFloat(center.row) + 0.5) * unit)
        }
      }
    }
    .frame(width: unit * CGFloat(orientation.width), height: unit * CGFloat(orientation.height))
    .accessibilityHidden(true)
  }
}

struct PlacementBadge: View {
  let player: Player
  let valid: Bool
  let size: CGFloat
  var planned = false

  var body: some View {
    Image(systemName: valid ? (planned ? "clock" : "checkmark") : "xmark")
      .font(.system(size: size * 0.55, weight: .heavy))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(valid ? player.badge : Color(rgb: 0x481120), in: Circle())
      .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
      .overlay { Circle().stroke(.black, lineWidth: 0.8) }
      .accessibilityHidden(true)
  }
}

struct Emblem: View {
  let side: CGFloat
  enum Entrance { case still, home, victory }
  var entrance: Entrance = .still
  @State private var assembled = false
  @Environment(\.reduceGameMotion) private var reduced

  var body: some View {
    ZStack {
      ForEach(Array([Player.yellow, .red, .green, .blue].enumerated()), id: \.offset) {
        index, player in
        let apart = entrance != .still && !assembled
        let victory = entrance == .victory
        let shift = apart && !reduced ? side * (victory ? 0.72 : 0.23) : 0
        let delay =
          victory
          ? Double(HapticScore(.win).pulses[player.rawValue].offset) / 1000
          : Double(player.rawValue) * 0.052
        TileFinish(
          silhouette: TileShape(
            contour: TileContour(TilePoint.emblem[index]),
            unit: side / 5, gap: side / 300, radius: side / 20), player: player
        )
        .scaleEffect(apart && !reduced ? 0.88 : 1)
        .rotationEffect(.degrees(apart && !reduced ? (victory ? -28 : -9) : 0))
        .offset(
          x: index == 0 || index == 3 ? -shift : shift,
          y: index < 2 ? -shift : shift
        )
        .opacity(apart ? 0 : 1)
        .animation(
          Motion.travel.animation(reduced: reduced).delay(delay),
          value: assembled)
      }
    }
    .frame(width: side, height: side)
    .onAppear {
      guard entrance != .still else { return }
      #if DEBUG
        MotionTrace.current?.mark(entrance == .victory ? "crown" : "assemble", .travel)
      #endif
      assembled = true
    }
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
