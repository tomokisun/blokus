/// The outline of a single board cell.
public enum CellShape: Hashable, Sendable {
  case square
  case triangleUp
  case triangleDown
}

/// Board layout for an edition: which `(x, y)` slots are playable and which cells touch by an edge or only by a corner.
///
/// Cells live in a `width x height` rectangle and `Board.rawCells` uses the same row-major indexing.
/// - classic: 20x20 squares. Edge neighbours are the 4 orthogonal cells, corner neighbours the 4 diagonal ones.
/// - trigon: a hexagon made of triangles with `side` triangles per edge (35x18 slots for side 9, 486 playable cells).
///   Cell `(x, y)` points up when `x + y` is even and down otherwise. A triangle shares an edge with 3 cells and
///   only a vertex with 9 more.
public struct BoardGeometry: Sendable {
  public let edition: GameEdition
  public let width: Int
  public let height: Int
  public let playableCellCount: Int
  /// Starting points any player may use for their first piece (trigon). Empty for classic, where each player starts in their own corner.
  public let sharedStartingPoints: [BoardPoint]
  /// Centre of the playable area, in cell coordinates.
  public let centerX: Double
  public let centerY: Double
  /// Horizontal distance covered by one step in `x`, relative to one row (1 for squares, 0.5 for triangles).
  public let horizontalStep: Double

  private let playable: [Bool]
  private let edgeNeighborTable: [[Int]]
  private let cornerNeighborTable: [[Int]]

  public static let classic = BoardGeometry.squareGrid(size: BoardConstants.boardSize)
  /// Trigon board for 2 or 4 players: hexagon of side 9.
  public static let trigon = BoardGeometry.triangleHexagon(side: 9, inset: 0)
  /// Trigon board for 3 players: the inner hexagon of side 8 (the outer ring of the side-9 board is unused).
  public static let trigonThreePlayer = BoardGeometry.triangleHexagon(side: 9, inset: 1)

  public static func geometry(for edition: GameEdition, playerCount: Int) -> BoardGeometry {
    switch edition {
    case .classic:
      return .classic
    case .trigon:
      return playerCount == 3 ? .trigonThreePlayer : .trigon
    }
  }

  public var cellCount: Int { width * height }

  public func contains(_ point: BoardPoint) -> Bool {
    point.x >= 0 && point.x < width && point.y >= 0 && point.y < height && playable[point.y * width + point.x]
  }

  public func isPlayable(index: Int) -> Bool {
    index >= 0 && index < playable.count && playable[index]
  }

  public func index(of point: BoardPoint) -> Int {
    point.y * width + point.x
  }

  public func point(at index: Int) -> BoardPoint {
    BoardPoint(x: index % width, y: index / width)
  }

  /// Playable cells sharing an edge with the cell at `index`.
  public func edgeNeighbors(of index: Int) -> [Int] {
    edgeNeighborTable[index]
  }

  /// Playable cells sharing only a corner (vertex) with the cell at `index`.
  public func cornerNeighbors(of index: Int) -> [Int] {
    cornerNeighborTable[index]
  }

  public func cellShape(at point: BoardPoint) -> CellShape {
    switch edition {
    case .classic:
      return .square
    case .trigon:
      return BoardGeometry.isUpTriangle(point) ? .triangleUp : .triangleDown
    }
  }

  /// Whether a piece variant may be anchored at `origin`.
  /// Triangle pieces keep their orientation only when shifted by an even `x + y`.
  public func isValidOrigin(_ origin: BoardPoint) -> Bool {
    switch edition {
    case .classic:
      return true
    case .trigon:
      return BoardGeometry.isUpTriangle(origin)
    }
  }

  /// Manhattan-style distance from the board centre, with `x` scaled to the cell shape.
  public func distanceFromCenter(_ point: BoardPoint) -> Double {
    abs(Double(point.x) - centerX) * horizontalStep + abs(Double(point.y) - centerY)
  }

  public static func isUpTriangle(_ point: BoardPoint) -> Bool {
    (point.x + point.y) & 1 == 0
  }

  // MARK: - Builders

  private init(
    edition: GameEdition,
    width: Int,
    height: Int,
    playable: [Bool],
    sharedStartingPoints: [BoardPoint],
    horizontalStep: Double,
    edgeOffsets: (BoardPoint) -> [(Int, Int)],
    cornerOffsets: (BoardPoint) -> [(Int, Int)]
  ) {
    self.edition = edition
    self.width = width
    self.height = height
    self.playable = playable
    self.playableCellCount = playable.filter { $0 }.count
    self.sharedStartingPoints = sharedStartingPoints
    self.horizontalStep = horizontalStep
    self.centerX = Double(width - 1) / 2
    self.centerY = Double(height - 1) / 2

    func neighbors(_ offsets: (BoardPoint) -> [(Int, Int)]) -> [[Int]] {
      (0..<(width * height)).map { index in
        let point = BoardPoint(x: index % width, y: index / width)
        guard playable[index] else { return [] }
        return offsets(point).compactMap { dx, dy in
          let x = point.x + dx
          let y = point.y + dy
          guard x >= 0, x < width, y >= 0, y < height, playable[y * width + x] else { return nil }
          return y * width + x
        }
      }
    }
    self.edgeNeighborTable = neighbors(edgeOffsets)
    self.cornerNeighborTable = neighbors(cornerOffsets)
  }

  private static func squareGrid(size: Int) -> BoardGeometry {
    BoardGeometry(
      edition: .classic,
      width: size,
      height: size,
      playable: Array(repeating: true, count: size * size),
      sharedStartingPoints: [],
      horizontalStep: 1,
      edgeOffsets: { _ in [(-1, 0), (1, 0), (0, -1), (0, 1)] },
      cornerOffsets: { _ in [(-1, -1), (1, -1), (-1, 1), (1, 1)] }
    )
  }

  /// Hexagon of triangles with `side` triangles per edge, flat top and bottom.
  /// Row `y` of the top half holds `2 * (side + y) + 1` triangles; the bottom half mirrors it.
  /// `inset` rings are removed from the outside (each ring trims one row at the top and bottom and two slots per row end).
  private static func triangleHexagon(side: Int, inset: Int) -> BoardGeometry {
    let width = 4 * side - 1
    let height = 2 * side
    var playable = Array(repeating: false, count: width * height)
    for y in inset..<(height - inset) {
      let distanceFromEdge = y < side ? y : height - 1 - y
      let lower = side - 1 - distanceFromEdge + 2 * inset
      let upper = 3 * side + distanceFromEdge - 2 * inset
      for x in lower..<upper {
        playable[y * width + x] = true
      }
    }

    // Six points on a circle around the centre, one per 60°; all lie inside the inset board as well.
    let midX = width / 2
    let starts = [
      BoardPoint(x: midX, y: 3),
      BoardPoint(x: midX + 8, y: 6),
      BoardPoint(x: midX + 8, y: height - 7),
      BoardPoint(x: midX, y: height - 4),
      BoardPoint(x: midX - 8, y: height - 7),
      BoardPoint(x: midX - 8, y: 6),
    ]

    return BoardGeometry(
      edition: .trigon,
      width: width,
      height: height,
      playable: playable,
      sharedStartingPoints: starts,
      horizontalStep: 0.5,
      edgeOffsets: { point in
        isUpTriangle(point)
          ? [(-1, 0), (1, 0), (0, 1)]
          : [(-1, 0), (1, 0), (0, -1)]
      },
      cornerOffsets: { point in
        isUpTriangle(point)
          ? [(-1, -1), (0, -1), (1, -1), (-2, 0), (2, 0), (-2, 1), (-1, 1), (1, 1), (2, 1)]
          : [(-1, 1), (0, 1), (1, 1), (-2, 0), (2, 0), (-2, -1), (-1, -1), (1, -1), (2, -1)]
      }
    )
  }
}
