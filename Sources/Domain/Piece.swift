public struct Piece: Codable, Hashable, Sendable {
  public var id: String
  public var edition: GameEdition
  public var baseCells: [BoardPoint]

  public init(id: String, edition: GameEdition = .classic, baseCells: [BoardPoint]) {
    self.id = id
    self.edition = edition
    self.baseCells = baseCells
  }

  private enum CodingKeys: String, CodingKey {
    case id
    case edition
    case baseCells
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try container.decode(String.self, forKey: .id)
    self.edition = try container.decodeIfPresent(GameEdition.self, forKey: .edition) ?? .classic
    self.baseCells = try container.decode([BoardPoint].self, forKey: .baseCells)
  }

  /// Every distinct orientation (rotations and mirror images) of the piece, each normalized to start at the top-left.
  /// Squares have up to 8 orientations, triangles up to 12.
  public var variants: [[BoardPoint]] {
    if let cached = PieceLibrary.variantsById[id], PieceLibrary.pieceById[id] == self {
      return cached
    }
    return PieceTransforms.variants(of: baseCells, edition: edition)
  }

  /// Index of the orientation reached by rotating variant `variantIndex` one step
  /// (90° for squares, 60° for triangles; counter-clockwise on screen).
  public func rotatedVariantIndex(from variantIndex: Int) -> Int? {
    transformedVariantIndex(from: variantIndex) { PieceTransforms.rotated($0, edition: edition) }
  }

  /// Index of the mirror image (left-right flip) of variant `variantIndex`.
  public func flippedVariantIndex(from variantIndex: Int) -> Int? {
    transformedVariantIndex(from: variantIndex) { PieceTransforms.mirrored($0, edition: edition) }
  }

  private func transformedVariantIndex(from variantIndex: Int, _ transform: ([BoardPoint]) -> [BoardPoint]) -> Int? {
    let all = variants
    guard all.indices.contains(variantIndex) else { return nil }
    let target = PieceTransforms.normalized(transform(all[variantIndex]), edition: edition)
    return all.firstIndex(of: target)
  }
}

/// Rotation, mirroring and normalization of piece cells for each cell shape.
///
/// Triangles use the board convention that `(x, y)` points up when `x + y` is even. They are transformed through
/// the triangular lattice of their vertices, and normalized by an even shift so that every cell keeps its orientation.
enum PieceTransforms {
  static func variants(of cells: [BoardPoint], edition: GameEdition) -> [[BoardPoint]] {
    var seen: Set<[BoardPoint]> = []
    var result: [[BoardPoint]] = []

    func add(_ candidate: [BoardPoint]) {
      let normalized = normalized(candidate, edition: edition)
      if seen.insert(normalized).inserted {
        result.append(normalized)
      }
    }

    let rotations = edition == .trigon ? 6 : 4
    var current = normalized(cells, edition: edition)
    for _ in 0..<rotations {
      add(current)
      add(mirrored(current, edition: edition))
      current = rotated(current, edition: edition)
    }
    return result
  }

  static func rotated(_ cells: [BoardPoint], edition: GameEdition) -> [BoardPoint] {
    switch edition {
    case .classic:
      return cells.map { BoardPoint(x: $0.y, y: -$0.x) }
    case .trigon:
      // 60° on the vertex lattice in axial coordinates: (q, s) -> (q + s, -q).
      return cells.map { transformTriangle($0) { q, s in (q + s, -q) } }
    }
  }

  static func mirrored(_ cells: [BoardPoint], edition: GameEdition) -> [BoardPoint] {
    switch edition {
    case .classic:
      return cells.map { BoardPoint(x: -$0.x, y: $0.y) }
    case .trigon:
      // Left-right mirror on the vertex lattice: (q, s) -> (-q - s, s).
      return cells.map { transformTriangle($0) { q, s in (-q - s, s) } }
    }
  }

  /// Shifts `cells` so the smallest y is 0 and the smallest x is 0 (or 1 for triangles when an odd shift would flip
  /// their orientation), then sorts them by x, then y.
  static func normalized(_ cells: [BoardPoint], edition: GameEdition) -> [BoardPoint] {
    guard let minX = cells.map(\.x).min(), let minY = cells.map(\.y).min() else { return [] }
    var dx = -minX
    let dy = -minY
    if edition == .trigon, (dx + dy) & 1 != 0 {
      dx += 1
    }
    return cells
      .map { BoardPoint(x: $0.x + dx, y: $0.y + dy) }
      .sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
  }

  /// Applies a linear map on axial vertex coordinates to the three corners of triangle `cell` and rebuilds the triangle.
  ///
  /// Vertices use doubled-x lattice coordinates `(p, r)` with `p + r` even: an up triangle `(x, y)` has corners
  /// `(x, y)`, `(x - 1, y + 1)`, `(x + 1, y + 1)`; a down triangle has `(x - 1, y)`, `(x + 1, y)`, `(x, y + 1)`.
  /// Axial coordinates are `q = (p - r) / 2`, `s = r`.
  private static func transformTriangle(_ cell: BoardPoint, _ map: (Int, Int) -> (Int, Int)) -> BoardPoint {
    let corners: [(Int, Int)] = BoardGeometry.isUpTriangle(cell)
      ? [(cell.x, cell.y), (cell.x - 1, cell.y + 1), (cell.x + 1, cell.y + 1)]
      : [(cell.x - 1, cell.y), (cell.x + 1, cell.y), (cell.x, cell.y + 1)]
    let mapped = corners.map { p, r -> (Int, Int) in
      let (q, s) = map((p - r) / 2, r)
      return (2 * q + s, s)
    }
    let top = mapped.map(\.1).min()!
    let topCorners = mapped.filter { $0.1 == top }
    if topCorners.count == 2 {
      // Flat edge on top: a down-pointing triangle centred between the two corners.
      return BoardPoint(x: (topCorners[0].0 + topCorners[1].0) / 2, y: top)
    }
    return BoardPoint(x: topCorners[0].0, y: top)
  }
}

public enum PieceLibrary {
  public static let currentVersion = 5

  /// Every piece of every edition, by id (ids are unique across editions).
  public static let pieceById: [String: Piece] = {
    Dictionary(uniqueKeysWithValues: allPieces.map { ($0.id, $0) })
  }()

  /// Orientations of every library piece, computed once.
  static let variantsById: [String: [[BoardPoint]]] = {
    Dictionary(uniqueKeysWithValues: allPieces.map { ($0.id, PieceTransforms.variants(of: $0.baseCells, edition: $0.edition)) })
  }()

  public static let allPieces: [Piece] = pieces + trigonPieces

  public static func pieces(for edition: GameEdition) -> [Piece] {
    switch edition {
    case .classic: return pieces
    case .trigon: return trigonPieces
    }
  }

  /// Classic pieces (polyominoes).
  public static let pieces: [Piece] = [
    Piece(id: "mono-1", baseCells: [BoardPoint(x: 0, y: 0)]),
    Piece(id: "domino-2", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0)]),
    Piece(id: "tri-3", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0)]),
    Piece(id: "tri-L-3", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0)]),
    Piece(id: "tetri-I-4", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0)]),
    Piece(id: "tetri-L-4", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 0, y: 2), BoardPoint(x: 1, y: 0)]),
    Piece(id: "tetri-O-4", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 1)]),
    Piece(id: "tetri-T-4", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 1, y: 1)]),
    Piece(id: "tetri-Z-4", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 1)]),
    Piece(id: "penta-I-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0), BoardPoint(x: 4, y: 0)]),
    Piece(id: "penta-P-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 1), BoardPoint(x: 0, y: 2)]),
    Piece(id: "penta-F-5", baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 1), BoardPoint(x: 1, y: 2), BoardPoint(x: 2, y: 0)]),
    Piece(id: "penta-L-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0), BoardPoint(x: 0, y: 1)]),
    Piece(id: "penta-T-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0), BoardPoint(x: 1, y: 1)]),
    Piece(id: "penta-U-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 1)]),
    Piece(id: "penta-V-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 0, y: 2), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0)]),
    Piece(id: "penta-W-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 1), BoardPoint(x: 2, y: 2)]),
    Piece(id: "penta-X-5", baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 1), BoardPoint(x: 1, y: 2)]),
    Piece(id: "penta-Y-5", baseCells: [BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 1), BoardPoint(x: 1, y: 0)]),
    Piece(id: "penta-Z-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 1, y: 2), BoardPoint(x: 2, y: 2)]),
    Piece(id: "penta-N-5", baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 1, y: 2), BoardPoint(x: 2, y: 2)])
  ]

  /// Blokus Trigon pieces: every free polyiamond of 1 to 6 triangles (1 + 1 + 1 + 3 + 4 + 12 = 22).
  /// Cells use the board convention: `(x, y)` points up when `x + y` is even.
  public static let trigonPieces: [Piece] = [
    Piece(id: "trigon-1", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0)]),
    Piece(id: "trigon-2", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0)]),
    Piece(id: "trigon-3", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0)]),
    Piece(id: "trigon-4a", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1)]),
    Piece(id: "trigon-4b", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-4c", edition: .trigon, baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-5a", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 0)]),
    Piece(id: "trigon-5b", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-5c", edition: .trigon, baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-5d", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0), BoardPoint(x: 4, y: 0)]),
    Piece(id: "trigon-6a", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1)]),
    Piece(id: "trigon-6b", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-6c", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-6d", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0)]),
    Piece(id: "trigon-6e", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0), BoardPoint(x: 3, y: 1)]),
    Piece(id: "trigon-6f", edition: .trigon, baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 1, y: 1), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0), BoardPoint(x: 3, y: 1)]),
    Piece(id: "trigon-6g", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 0, y: 1), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0), BoardPoint(x: 4, y: 0)]),
    Piece(id: "trigon-6h", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0), BoardPoint(x: 4, y: 0)]),
    Piece(id: "trigon-6i", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 1), BoardPoint(x: 4, y: 1)]),
    Piece(id: "trigon-6j", edition: .trigon, baseCells: [BoardPoint(x: 0, y: 0), BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 3, y: 0), BoardPoint(x: 4, y: 0), BoardPoint(x: 5, y: 0)]),
    Piece(id: "trigon-6k", edition: .trigon, baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 0), BoardPoint(x: 4, y: 0), BoardPoint(x: 5, y: 0)]),
    Piece(id: "trigon-6l", edition: .trigon, baseCells: [BoardPoint(x: 1, y: 0), BoardPoint(x: 2, y: 0), BoardPoint(x: 2, y: 1), BoardPoint(x: 3, y: 1), BoardPoint(x: 4, y: 1), BoardPoint(x: 5, y: 1)])
  ]
}
