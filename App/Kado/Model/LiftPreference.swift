import CoreGraphics
import KadoRules

struct LiftPreference: Codable, Equatable, Sendable {
  private static let range = -4...16
  private var points = 0
  private var direction = 0

  init() {}

  var extraClearance: CGFloat { CGFloat(points) }

  mutating func recordCorrection(from drop: Move, to placement: Move) {
    guard drop.orientation == placement.orientation, drop.isOnBoard, placement.isOnBoard,
      abs(drop.origin.column - placement.origin.column) <= 1
    else { return }
    let rows = drop.origin.row - placement.origin.row
    guard (1...2).contains(abs(rows)) else { return }
    let step = rows.signum()
    if direction == step {
      let next = points + step * 2
      if Self.range.contains(next) { points = next }
    }
    direction = step
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    points = try fields.decode(Int.self, forKey: .points)
    direction = try fields.decode(Int.self, forKey: .direction)
    guard Self.range.contains(points), points.isMultiple(of: 2), (-1...1).contains(direction) else {
      throw DecodingError.dataCorruptedError(
        forKey: .points, in: fields, debugDescription: "Invalid lift adjustment")
    }
  }
}
