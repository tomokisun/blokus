import CoreGraphics

enum ThumbSide: String, Codable, Sendable {
  case left, right

  init?(touch: CGPoint, in source: CGRect, board: CGRect) {
    guard source.width > 0, board.width > 0, source.contains(touch) else { return nil }
    let bias = (touch.x - source.midX) / source.width
    if abs(bias) >= 0.1 {
      self = bias < 0 ? .left : .right
    } else {
      let reach = (touch.x - board.midX) / board.width
      guard abs(reach) > 0.3 else { return nil }
      self = reach < 0 ? .left : .right
    }
  }
}

struct HandPreference: Codable, Equatable, Sendable {
  private static let threshold = 5
  private static let limit = 9
  private(set) var side: ThumbSide = .right
  private var evidence = 0

  init() {}

  mutating func record(_ touch: ThumbSide) {
    let step = touch == .right ? 1 : -1
    evidence = max(-Self.limit, min(Self.limit, evidence + step))
    if abs(evidence) >= Self.threshold { side = evidence < 0 ? .left : .right }
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    side = try fields.decode(ThumbSide.self, forKey: .side)
    evidence = try fields.decode(Int.self, forKey: .evidence)
    guard (-Self.limit...Self.limit).contains(evidence),
      evidence > -Self.threshold || side == .left,
      evidence < Self.threshold || side == .right
    else {
      throw DecodingError.dataCorruptedError(
        forKey: .evidence, in: fields, debugDescription: "Invalid hand preference")
    }
  }
}
