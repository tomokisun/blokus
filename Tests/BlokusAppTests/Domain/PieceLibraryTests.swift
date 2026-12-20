import Testing
import Domain

extension AppBaseSuite {
  /// The 21 free polyominoes of sizes 1 to 5, drawn with `#` for a cell (row = y, column = x).
  private static let classicShapes: [String: [String]] = [
    "mono-1": ["#"],
    "domino-2": ["##"],
    "tri-3": ["###"],
    "tri-L-3": ["##", "#."],
    "tetri-I-4": ["####"],
    "tetri-L-4": ["###", "#.."],
    "tetri-O-4": ["##", "##"],
    "tetri-T-4": ["###", ".#."],
    "tetri-Z-4": ["##.", ".##"],
    "penta-I-5": ["#####"],
    "penta-P-5": ["##", "##", "#."],
    "penta-F-5": [".##", "##.", ".#."],
    "penta-L-5": ["####", "#..."],
    "penta-T-5": ["###", ".#.", ".#."],
    "penta-U-5": ["#.#", "###"],
    "penta-V-5": ["#..", "#..", "###"],
    "penta-W-5": ["#..", "##.", ".##"],
    "penta-X-5": [".#.", "###", ".#."],
    "penta-Y-5": ["####", ".#.."],
    "penta-Z-5": ["##.", ".#.", ".##"],
    "penta-N-5": ["###.", "..##"],
  ]

  @Test
  func classicPiecesAreTwentyOneDistinctShapes() {
    let pieces = PieceLibrary.pieces
    #expect(pieces.count == 21)
    #expect(Set(pieces.map(\.id)).count == 21)

    var idsByShape: [String: [String]] = [:]
    for piece in pieces {
      idsByShape[Self.freeShapeKey(piece.baseCells), default: []].append(piece.id)
    }
    let duplicates = idsByShape.values.filter { $0.count > 1 }.map { $0.sorted() }
    #expect(duplicates.isEmpty, "pieces sharing one shape: \(duplicates)")
  }

  @Test
  func classicPiecesHaveTheirNamedShapes() {
    #expect(Set(PieceLibrary.pieces.map(\.id)) == Set(Self.classicShapes.keys))
    for piece in PieceLibrary.pieces {
      guard let rows = Self.classicShapes[piece.id] else { continue }
      #expect(
        Self.freeShapeKey(piece.baseCells) == Self.freeShapeKey(Self.cells(rows)),
        "\(piece.id) does not have the shape \(rows)"
      )
    }
  }

  @Test
  func classicPiecesHaveTheStandardSizesAndOrientations() {
    let sizes = Dictionary(grouping: PieceLibrary.pieces, by: \.baseCells.count).mapValues(\.count)
    #expect(sizes == [1: 1, 2: 1, 3: 2, 4: 5, 5: 12])
    #expect(PieceLibrary.pieces.reduce(0) { $0 + $1.baseCells.count } == 89)

    let orientations = Dictionary(uniqueKeysWithValues: PieceLibrary.pieces.map { ($0.id, $0.variants.count) })
    #expect(orientations["penta-T-5"] == 4)
    #expect(orientations["penta-N-5"] == 8)
    #expect(orientations["penta-Y-5"] == 8)
    #expect(orientations["penta-Z-5"] == 4)
    #expect(orientations.values.reduce(0, +) == 91)
  }

  private static func cells(_ rows: [String]) -> [BoardPoint] {
    rows.enumerated().flatMap { y, row in
      row.enumerated().compactMap { x, mark in mark == "#" ? BoardPoint(x: x, y: y) : nil }
    }
  }

  /// A key that is equal for two cell sets exactly when one is a rotation or mirror image of the other.
  private static func freeShapeKey(_ cells: [BoardPoint]) -> String {
    var keys: [String] = []
    var current = cells
    for _ in 0..<4 {
      keys.append(normalizedKey(current))
      keys.append(normalizedKey(current.map { BoardPoint(x: -$0.x, y: $0.y) }))
      current = current.map { BoardPoint(x: -$0.y, y: $0.x) }
    }
    return keys.min() ?? ""
  }

  private static func normalizedKey(_ cells: [BoardPoint]) -> String {
    let minX = cells.map(\.x).min() ?? 0
    let minY = cells.map(\.y).min() ?? 0
    return cells
      .map { ($0.x - minX, $0.y - minY) }
      .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }
      .map { "\($0.0),\($0.1)" }
      .joined(separator: ";")
  }
}
