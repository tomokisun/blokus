public struct CellSet: Equatable, Sendable, Sequence {
  @usableFromInline
  let bits: SIMD4<UInt64>

  @usableFromInline
  init(_ bits: SIMD4<UInt64>) {
    self.bits = bits
  }

  package init() { bits = .zero }

  package init(_ cell: Cell) {
    precondition(cell.isOnBoard)
    var lanes = SIMD4<UInt64>.zero
    lanes[cell.row >> 2] = 1 &<< cell.bitIndex
    bits = lanes
  }

  @inlinable
  public var count: Int {
    bits[0].nonzeroBitCount &+ bits[1].nonzeroBitCount
      &+ bits[2].nonzeroBitCount &+ bits[3].nonzeroBitCount
  }

  @inlinable
  public var isEmpty: Bool { (bits[0] | bits[1] | bits[2] | bits[3]) == 0 }

  public func contains(_ cell: Cell) -> Bool {
    cell.isOnBoard && intersects(CellSet(cell))
  }

  @inlinable
  package func intersects(_ other: Self) -> Bool {
    !(self & other).isEmpty
  }

  @inlinable
  package static func & (lhs: Self, rhs: Self) -> Self { Self(lhs.bits & rhs.bits) }

  @inlinable
  package static func | (lhs: Self, rhs: Self) -> Self { Self(lhs.bits | rhs.bits) }

  @inlinable
  package static func - (lhs: Self, rhs: Self) -> Self { Self(lhs.bits & ~rhs.bits) }

  @usableFromInline
  static let board = SIMD4<UInt64>(
    0x3fff_3fff_3fff_3fff, 0x3fff_3fff_3fff_3fff, 0x3fff_3fff_3fff_3fff, 0x3fff_3fff
  )

  @inlinable
  var horizontal: Self {
    Self(((bits &<< 1) | (bits &>> 1)) & Self.board)
  }

  @inlinable
  var vertical: Self {
    let up = (bits &>> 16) | (SIMD4(bits[1], bits[2], bits[3], 0) &<< 48)
    let down = (bits &<< 16) | (SIMD4(0, bits[0], bits[1], bits[2]) &>> 48)
    return Self((up | down) & Self.board)
  }

  @inlinable
  package var edges: Self { horizontal | vertical }

  @inlinable
  package var diagonals: Self { vertical.horizontal }

  @inlinable
  package var neighbors: Self {
    let rows = vertical
    return rows | (self | rows).horizontal
  }

  func firstBit() -> Int? {
    if bits[0] != 0 { return bits[0].trailingZeroBitCount }
    if bits[1] != 0 { return 64 + bits[1].trailingZeroBitCount }
    if bits[2] != 0 { return 128 + bits[2].trailingZeroBitCount }
    if bits[3] != 0 { return 192 + bits[3].trailingZeroBitCount }
    return nil
  }

  mutating func popBit() -> Int? {
    guard let bit = firstBit() else { return nil }
    var lanes = bits
    let index = bit >> 6
    lanes[index] &= lanes[index] &- 1
    self = Self(lanes)
    return bit
  }

  public struct Iterator: IteratorProtocol {
    fileprivate var remaining: CellSet

    public mutating func next() -> Cell? {
      guard let bit = remaining.popBit() else { return nil }
      return Cell(row: bit >> 4, column: bit & 15)
    }
  }

  public func makeIterator() -> Iterator { Iterator(remaining: self) }
}

extension Cell {
  var bitIndex: Int { (row << 4) | column }
}
