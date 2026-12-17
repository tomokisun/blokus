public enum Player: Int, CaseIterable, Codable, Sendable {
  case blue, yellow, red, green

  public var next: Self {
    switch self {
    case .blue: .yellow
    case .yellow: .red
    case .red: .green
    case .green: .blue
    }
  }

  public var start: Cell {
    let end = Cell.boardSize - 1
    return switch self {
    case .blue: Cell(row: end, column: 0)
    case .yellow: Cell(row: 0, column: 0)
    case .red: Cell(row: 0, column: end)
    case .green: Cell(row: end, column: end)
    }
  }
}

public struct Seats<Value: Sendable>: Sendable {
  public var blue: Value
  public var yellow: Value
  public var red: Value
  public var green: Value

  public init(blue: Value, yellow: Value, red: Value, green: Value) {
    self.blue = blue
    self.yellow = yellow
    self.red = red
    self.green = green
  }

  public subscript(player: Player) -> Value {
    get {
      switch player {
      case .blue: blue
      case .yellow: yellow
      case .red: red
      case .green: green
      }
    }
    set {
      switch player {
      case .blue: blue = newValue
      case .yellow: yellow = newValue
      case .red: red = newValue
      case .green: green = newValue
      }
    }
  }
}

extension Seats: Equatable where Value: Equatable {}
extension Seats: Codable where Value: Codable {}
