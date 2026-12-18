import KadoRules

struct PiecePose: Hashable, Sendable {
  let source: Orientation
  private(set) var facing: Orientation
  private(set) var quarterTurns = 0
  private(set) var horizontalFlips = 0
  private(set) var verticalFlips = 0

  init(_ source: Orientation) {
    self.source = source
    self.facing = source
  }

  mutating func rotate() {
    quarterTurns += 1
    facing = facing.rotatedClockwise()
  }

  mutating func mirror() {
    if quarterTurns.isMultiple(of: 2) {
      horizontalFlips += 1
    } else {
      verticalFlips += 1
    }
    facing = facing.flippedHorizontally()
  }
}
