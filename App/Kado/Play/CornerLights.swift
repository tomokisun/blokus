import KadoRules
import SwiftUI

@MainActor
final class CornerLights {
  private var current: CellSet?
  private var marks: [Cell: CALayer] = [:]

  func clear() {
    for light in marks.values { light.removeFromSuperlayer() }
    marks.removeAll(keepingCapacity: true)
    current = nil
  }

  func update(
    _ open: CellSet?, in board: CALayer, player: Player, unit: CGFloat,
    increased: Bool, traits: UITraitCollection, arriving: Bool
  ) {
    guard open != current else { return }
    guard let open else { return clear() }
    for (cell, light) in marks where !open.contains(cell) {
      light.removeFromSuperlayer()
      marks[cell] = nil
    }
    let diameter = unit * 0.26 * (increased ? 1.4 : 1)
    let color = UIColor(player.accent).resolvedColor(with: traits).cgColor
    let opacity: Float = increased ? 1 : 0.70
    for cell in open where current?.contains(cell) != true {
      let light = CALayer()
      light.bounds.size = CGSize(width: diameter, height: diameter)
      light.position = CGPoint(
        x: (CGFloat(cell.column) + 0.5) * unit, y: (CGFloat(cell.row) + 0.5) * unit)
      light.cornerRadius = diameter / 2
      light.backgroundColor = color
      light.opacity = arriving ? 0 : opacity
      board.insertSublayer(light, at: 0)
      marks[cell] = light
      if arriving {
        light.fade(
          to: opacity, delay: Double(Rhythm.ripple(0)) / 1000, duration: Rhythm.shortFadeSeconds)
      }
    }
    current = open
  }
}
