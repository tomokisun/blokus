public enum Piece: UInt8, CaseIterable, Codable, Sendable {
  case monomino, domino
  case i3, v3
  case i4, o4, t4, l4, z4
  case f5, i5, l5, n5, p5, t5, u5, v5, w5, x5, y5, z5

  @inlinable
  public var size: Int {
    switch self {
    case .monomino: 1
    case .domino: 2
    case .i3, .v3: 3
    case .i4, .o4, .t4, .l4, .z4: 4
    default: 5
    }
  }

  public var orientations: [Orientation] {
    Self.catalogue[Int(rawValue)].orientations
  }

  public var initialOrientation: Orientation { orientations[0] }

  fileprivate static let catalogue = allCases.map { Geometry(piece: $0) }

  fileprivate var rows: [String] {
    switch self {
    case .monomino: ["#"]
    case .domino: ["##"]
    case .i3: ["###"]
    case .v3: ["#.", "##"]
    case .i4: ["####"]
    case .o4: ["##", "##"]
    case .t4: ["###", ".#."]
    case .l4: ["#.", "#.", "##"]
    case .z4: ["##.", ".##"]
    case .f5: [".##", "##.", ".#."]
    case .i5: ["#####"]
    case .l5: ["#.", "#.", "#.", "##"]
    case .n5: ["##..", ".###"]
    case .p5: ["##", "##", "#."]
    case .t5: ["###", ".#.", ".#."]
    case .u5: ["#.#", "###"]
    case .v5: ["#..", "#..", "###"]
    case .w5: ["#..", "##.", ".##"]
    case .x5: [".#.", "###", ".#."]
    case .y5: ["####", ".#.."]
    case .z5: ["##.", ".#.", ".##"]
    }
  }
}

public struct Orientation: Hashable, Codable, Sendable {
  public let piece: Piece
  private let index: UInt8

  var catalogueSlot: Int { Int(piece.rawValue) * 8 + Int(index) }

  fileprivate init(piece: Piece, index: Int) {
    self.piece = piece
    self.index = UInt8(index)
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let piece = try values.decode(Piece.self, forKey: .piece)
    let index = try values.decode(UInt8.self, forKey: .index)
    guard piece.orientations.indices.contains(Int(index)) else {
      throw DecodingError.dataCorruptedError(
        forKey: .index, in: values, debugDescription: "Unknown orientation for this piece"
      )
    }
    self = piece.orientations[Int(index)]
  }

  private var geometry: Geometry { Piece.catalogue[Int(piece.rawValue)] }
  private var shape: Shape { geometry.shapes[Int(index)] }

  public var cells: [Cell] { shape.cells }
  public var width: Int { shape.width }
  public var height: Int { shape.height }

  public func rotatedClockwise() -> Orientation { geometry.rotations[Int(index)] }
  public func flippedHorizontally() -> Orientation { geometry.reflections[Int(index)] }
}

private struct Geometry: Sendable {
  let shapes: [Shape]
  let orientations: [Orientation]
  let rotations: [Orientation]
  let reflections: [Orientation]

  init(piece: Piece) {
    let initial = Shape(
      piece.rows.enumerated().flatMap { row, line in
        line.enumerated().compactMap { column, value in
          value == "#" ? Cell(row: row, column: column) : nil
        }
      })
    var variants: [Shape] = []
    for var shape in [initial, initial.reflected] {
      for _ in 0..<4 {
        if !variants.contains(shape) { variants.append(shape) }
        shape = shape.rotated
      }
    }

    func orientation(_ shape: Shape) -> Orientation {
      Orientation(piece: piece, index: variants.firstIndex(of: shape)!)
    }

    shapes = variants
    orientations = variants.map(orientation)
    rotations = variants.map { orientation($0.rotated) }
    reflections = variants.map { orientation($0.reflected) }
  }
}

private struct Shape: Equatable, Sendable {
  let cells: [Cell]
  let width: Int
  let height: Int

  init(_ cells: [Cell]) {
    self.cells = cells.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
    width = cells.map(\.column).max()! + 1
    height = cells.map(\.row).max()! + 1
  }

  var rotated: Shape {
    Shape(cells.map { Cell(row: $0.column, column: height - 1 - $0.row) })
  }

  var reflected: Shape {
    Shape(cells.map { Cell(row: $0.row, column: width - 1 - $0.column) })
  }
}
