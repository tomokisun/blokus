import KadoRules

struct OrientationMemory: Codable, Equatable, Sendable {
  private static let limit = 240
  private var votes = Piece.allCases.map {
    Array(repeating: UInt8(0), count: $0.orientations.count)
  }

  init() {}

  func preferred(for piece: Piece) -> Orientation {
    let counts = votes[Int(piece.rawValue)]
    guard let highest = counts.max(), highest >= 2, counts.reduce(0, { $0 + Int($1) }) >= 3,
      let winner = counts.firstIndex(of: highest), winner == counts.lastIndex(of: highest)
    else { return piece.initialOrientation }
    return piece.orientations[winner]
  }

  mutating func record(_ facing: Orientation) {
    let piece = facing.piece
    guard piece.orientations.count > 1,
      let index = piece.orientations.firstIndex(of: facing)
    else { return }
    let row = Int(piece.rawValue)
    if votes[row].reduce(0, { $0 + Int($1) }) >= Self.limit {
      votes[row] = votes[row].map { $0 / 2 }
    }
    votes[row][index] += 1
  }

  init(from decoder: any Decoder) throws {
    let source = try decoder.singleValueContainer()
    let counts = try source.decode([[UInt8]].self)
    guard counts.count == Piece.allCases.count,
      zip(counts, Piece.allCases).allSatisfy({ row, piece in
        row.count == piece.orientations.count && row.reduce(0, { $0 + Int($1) }) <= Self.limit
      })
    else {
      throw DecodingError.dataCorruptedError(
        in: source, debugDescription: "Invalid orientation counts")
    }
    votes = counts
  }

  func encode(to encoder: any Encoder) throws {
    var target = encoder.singleValueContainer()
    try target.encode(votes)
  }
}
