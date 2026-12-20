extension LevelScale {
  static let calibrated = LevelScale(
    ratings: [
      800, 852, 914, 980, 1043, 1096, 1152, 1213, 1275, 1331,
      1396, 1460, 1517, 1575, 1628, 1683, 1744, 1815, 1904, 1991,
      2049, 2113, 2174, 2245, 2307, 2357, 2421, 2508, 2564, 2630,
    ])!
}

extension TableMode {
  public var offsets: TableOffsets {
    switch self {
    case .normal: TableOffsets(rival: 85, firstOther: -30, secondOther: -240)
    case .relief: TableOffsets(rival: -20, firstOther: -130, secondOther: -200)
    case .welcome: TableOffsets(rival: -130, firstOther: -190, secondOther: -190)
    }
  }
}
