public struct PlayerState: Equatable, Sendable {
  public private(set) var inventory = Inventory()
  public private(set) var cells = CellSet()
  public private(set) var openCorners: CellSet
  public internal(set) var hasPassed = false
  package private(set) var edges = CellSet()

  init(_ player: Player) {
    openCorners = CellSet(player.start)
  }

  public var isOut: Bool { hasPassed || inventory.piecesLeft == 0 }
  public var score: Int { inventory.score }

  mutating func place(_ placement: Placement, occupied: CellSet) {
    inventory.use(placement.orientation.piece)
    cells = cells | placement.cells
    edges = edges | placement.cells.edges
    openCorners = (openCorners | placement.cells.diagonals) - (edges | occupied)
  }

  mutating func coverCorners(with mask: CellSet) {
    openCorners = openCorners - mask
  }

  func canMove(occupied: CellSet) -> Bool {
    guard !isOut, !openCorners.isEmpty else { return false }
    if inventory.contains(.monomino) { return true }
    return visitPlacements(occupied: occupied) { _ in true }
  }

  @discardableResult
  func visitPlacements(occupied: CellSet, until stop: (Placement) -> Bool) -> Bool {
    guard !isOut else { return false }
    var anchors = openCorners
    var blocked = occupied | edges
    let choices = Placement.covering
    while let bit = anchors.popBit() {
      for placement in choices[bit] {
        if inventory.bits & placement.pieceBit != 0, !blocked.intersects(placement.cells),
          stop(placement)
        {
          return true
        }
      }
      blocked = blocked | (openCorners - anchors)
    }
    return false
  }
}
