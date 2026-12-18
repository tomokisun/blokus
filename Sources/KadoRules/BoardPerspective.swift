public struct BoardPerspective: Sendable, Equatable {
  public let viewer: Player

  public init(_ viewer: Player) {
    self.viewer = viewer
  }

  package func seat(_ offset: Int) -> Player {
    Player(rawValue: (viewer.rawValue + offset) % 4)!
  }

  package var screenIndices: [Int] { Self.screenIndicesBySeat[viewer.rawValue] }

  private static let screenIndicesBySeat = Player.allCases.map { player in
    let view = BoardPerspective(player)
    return (0..<Cell.bitCapacity).map { bit in
      let cell = Cell(bitIndex: bit)
      return cell.isOnBoard ? view.index(of: cell) : 0
    }
  }

  private var inverse: Self {
    Self(Player(rawValue: (4 - viewer.rawValue) % 4)!)
  }

  @inlinable
  public func screen(_ cell: Cell) -> Cell {
    let last = Cell.boardSize - 1
    switch viewer {
    case .blue: return cell
    case .yellow: return Cell(row: last &- cell.column, column: cell.row)
    case .red: return Cell(row: last &- cell.row, column: last &- cell.column)
    case .green: return Cell(row: cell.column, column: last &- cell.row)
    }
  }

  public func canonical(_ cell: Cell) -> Cell { inverse.screen(cell) }

  @inlinable
  package func index(of cell: Cell) -> Int {
    let visible = screen(cell)
    return visible.row * Cell.boardSize + visible.column
  }

  public func screen(_ move: Move) -> Move {
    guard viewer != .blue else { return move }
    let first = screen(move.origin)
    let last = screen(
      Cell(
        row: move.origin.row &+ (move.orientation.height - 1),
        column: move.origin.column &+ (move.orientation.width - 1)))
    var facing = move.orientation
    for _ in viewer.rawValue..<4 { facing = facing.rotatedClockwise() }
    return Move(
      orientation: facing,
      origin: Cell(row: min(first.row, last.row), column: min(first.column, last.column)))
  }

  public func canonical(_ move: Move) -> Move { inverse.screen(move) }

  func screen(_ cells: CellSet) -> CellSet {
    cells.reduce(CellSet()) { $0 | CellSet(screen($1)) }
  }
}
