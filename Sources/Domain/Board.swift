import Foundation

public struct Board: Hashable, Sendable {
  /// Compact storage: 0=empty, 1=blue, 2=yellow, 3=red, 4=green
  public var rawCells: [UInt8]
  /// Cells per row of `rawCells` (row-major). Matches `BoardGeometry.width` of the game's edition.
  public let width: Int

  public init() {
    self.init(geometry: .classic)
  }

  public init(geometry: BoardGeometry) {
    self.rawCells = Array(repeating: 0, count: geometry.cellCount)
    self.width = geometry.width
  }

  public init(rawCells: [UInt8], width: Int = BoardConstants.boardSize) {
    self.rawCells = rawCells
    self.width = width
  }

  /// Compatibility: initialize from [PlayerID?]
  public init(cells: [PlayerID?], width: Int = BoardConstants.boardSize) {
    self.rawCells = cells.map { $0?.compactIndex ?? 0 }
    self.width = width
  }

  /// Compatibility: read cells as [PlayerID?]
  public var cells: [PlayerID?] {
    rawCells.map { PlayerID.from(compactIndex: $0) }
  }

  // MARK: - BoardPoint access

  public subscript(point: BoardPoint) -> PlayerID? {
    get { PlayerID.from(compactIndex: rawCells[index(of: point)]) }
    set { rawCells[index(of: point)] = newValue?.compactIndex ?? 0 }
  }

  // MARK: - Int index access

  public subscript(index: Int) -> PlayerID? {
    get { PlayerID.from(compactIndex: rawCells[index]) }
    set { rawCells[index] = newValue?.compactIndex ?? 0 }
  }

  // MARK: - Index conversion

  public func index(of point: BoardPoint) -> Int {
    point.y * width + point.x
  }

  public func point(at index: Int) -> BoardPoint {
    BoardPoint(x: index % width, y: index / width)
  }

  /// Classic (20x20) index of `point`.
  public static func index(_ point: BoardPoint) -> Int {
    point.y * BoardConstants.boardSize + point.x
  }

  /// Classic (20x20) point at `index`.
  public static func boardPoint(for index: Int) -> BoardPoint {
    BoardPoint(x: index % BoardConstants.boardSize, y: index / BoardConstants.boardSize)
  }

  // MARK: - Queries

  public func contains(where predicate: (PlayerID?) -> Bool) -> Bool {
    rawCells.contains { predicate(PlayerID.from(compactIndex: $0)) }
  }

  public func filter(_ isIncluded: (PlayerID?) -> Bool) -> [PlayerID?] {
    rawCells.compactMap { PlayerID.from(compactIndex: $0) }.filter(isIncluded).map { Optional($0) }
  }

  public var indices: Range<Int> {
    rawCells.indices
  }
}

// MARK: - Codable (encode/decode as [PlayerID?] for compatibility)

extension Board: Codable {
  private enum CodingKeys: String, CodingKey {
    case cells
    case width
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let playerCells = try container.decode([PlayerID?].self, forKey: .cells)
    self.rawCells = playerCells.map { $0?.compactIndex ?? 0 }
    // Boards saved before editions existed are always the classic 20x20 grid.
    self.width = try container.decodeIfPresent(Int.self, forKey: .width) ?? BoardConstants.boardSize
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(cells, forKey: .cells)
    try container.encode(width, forKey: .width)
  }
}
