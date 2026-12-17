public struct Cell: Hashable, Codable, Sendable {
  public static let boardSize = 20

  public let row: Int
  public let column: Int

  public init(row: Int, column: Int) {
    self.row = row
    self.column = column
  }

  public var isOnBoard: Bool {
    (0..<Self.boardSize).contains(row) && (0..<Self.boardSize).contains(column)
  }

  func translated(by offset: Cell) -> Cell {
    Cell(row: row &+ offset.row, column: column &+ offset.column)
  }
}
