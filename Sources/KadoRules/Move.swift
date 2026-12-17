public struct Move: Hashable, Codable, Sendable {
  public let orientation: Orientation
  public let origin: Cell

  public init(orientation: Orientation, origin: Cell) {
    self.orientation = orientation
    self.origin = origin
  }

  public var piece: Piece { orientation.piece }

  public var cells: [Cell] {
    orientation.cells.map { origin.translated(by: $0) }
  }

  public var isOnBoard: Bool {
    origin.isOnBoard && origin.row + orientation.height <= Cell.boardSize
      && origin.column + orientation.width <= Cell.boardSize
  }
}
