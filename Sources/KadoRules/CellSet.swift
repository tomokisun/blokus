public struct CellSet: Equatable, Sendable, Sequence {
  @usableFromInline
  let bits: SIMD8<UInt64>

  @usableFromInline
  init(_ bits: SIMD8<UInt64>) {
    self.bits = bits
  }

  package init() { bits = .zero }

  package init(_ cell: Cell) {
    precondition(cell.isOnBoard)
    var lanes = SIMD8<UInt64>.zero
    lanes[cell.row / 3] = 1 &<< cell.bitIndex
    bits = lanes
  }

  @inlinable @inline(__always)
  public var count: Int {
    bits[0].nonzeroBitCount &+ bits[1].nonzeroBitCount
      &+ bits[2].nonzeroBitCount &+ bits[3].nonzeroBitCount
      &+ bits[4].nonzeroBitCount &+ bits[5].nonzeroBitCount &+ bits[6].nonzeroBitCount
  }

  @inlinable @inline(__always)
  public var isEmpty: Bool {
    (bits[0] | bits[1] | bits[2] | bits[3] | bits[4] | bits[5] | bits[6]) == 0
  }

  public func contains(_ cell: Cell) -> Bool {
    cell.isOnBoard && bits[cell.row / 3] & (1 &<< cell.bitIndex) != 0
  }

  @inlinable @inline(__always)
  package func intersects(_ other: Self) -> Bool {
    let rhs = other.bits
    let overlap =
      (bits[0] & rhs[0]) | (bits[1] & rhs[1]) | (bits[2] & rhs[2]) | (bits[3] & rhs[3])
      | (bits[4] & rhs[4]) | (bits[5] & rhs[5]) | (bits[6] & rhs[6])
    return overlap != 0
  }

  @inlinable @inline(__always)
  package static func & (lhs: Self, rhs: Self) -> Self { Self(lhs.bits & rhs.bits) }

  @inlinable @inline(__always)
  package static func | (lhs: Self, rhs: Self) -> Self { Self(lhs.bits | rhs.bits) }

  @inlinable @inline(__always)
  package static func - (lhs: Self, rhs: Self) -> Self { Self(lhs.bits & ~rhs.bits) }

  @usableFromInline
  static let board: SIMD8<UInt64> = {
    let row: UInt64 = 0x000f_ffff
    let twoRows = row | (row << 21)
    let threeRows = twoRows | (row << 42)
    return SIMD8(threeRows, threeRows, threeRows, threeRows, threeRows, threeRows, twoRows, 0)
  }()

  @inlinable @inline(__always)
  var horizontal: Self {
    Self(((bits &<< 1) | (bits &>> 1)) & Self.board)
  }

  @inlinable @inline(__always)
  var vertical: Self {
    let above = SIMD8(0, bits[0], bits[1], bits[2], bits[3], bits[4], bits[5], 0)
    let below = SIMD8(bits[1], bits[2], bits[3], bits[4], bits[5], bits[6], 0, 0)
    let up = (bits &>> 21) | (below &<< 42)
    let down = (bits &<< 21) | (above &>> 42)
    return Self((up | down) & Self.board)
  }

  @inlinable @inline(__always)
  package var edges: Self { horizontal | vertical }

  @inlinable @inline(__always)
  package var diagonals: Self { vertical.horizontal }

  @inlinable @inline(__always)
  package var neighbors: Self {
    let rows = vertical
    return rows | (self | rows).horizontal
  }

  @inlinable @inline(__always)
  package func forEachBit(_ visit: (Int) -> Void) {
    for lane in 0..<7 {
      var word = bits[lane]
      while word != 0 {
        visit(lane &* 64 &+ word.trailingZeroBitCount)
        word &= word &- 1
      }
    }
  }

  func firstBit() -> Int? {
    if bits[0] != 0 { return bits[0].trailingZeroBitCount }
    if bits[1] != 0 { return 64 + bits[1].trailingZeroBitCount }
    if bits[2] != 0 { return 128 + bits[2].trailingZeroBitCount }
    if bits[3] != 0 { return 192 + bits[3].trailingZeroBitCount }
    if bits[4] != 0 { return 256 + bits[4].trailingZeroBitCount }
    if bits[5] != 0 { return 320 + bits[5].trailingZeroBitCount }
    if bits[6] != 0 { return 384 + bits[6].trailingZeroBitCount }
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
      return Cell(bitIndex: bit)
    }
  }

  public func makeIterator() -> Iterator { Iterator(remaining: self) }
}

extension Cell {
  static let bitCapacity = 7 * 64

  init(bitIndex: Int) {
    let local = bitIndex & 63
    self.init(row: (bitIndex >> 6) * 3 + local / 21, column: local % 21)
  }

  var bitIndex: Int { (row / 3) * 64 + (row % 3) * 21 + column }
}
