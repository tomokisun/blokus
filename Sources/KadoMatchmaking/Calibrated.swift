extension LevelScale {
  static let calibrated = LevelScale(
    ratings: [
      800, 852, 914, 980, 1043, 1096, 1152, 1213, 1275, 1331,
      1396, 1460, 1517, 1575, 1628, 1683, 1744, 1815, 1904, 1991,
      2049, 2113, 2174, 2245, 2307, 2357, 2421, 2508,
    ])!
}

extension TableMode {
  public var offsets: TableOffsets {
    switch self {
    case .normal: TableOffsets(rival: 135, firstOther: -20, secondOther: -105)
    case .relief: TableOffsets(rival: 50, firstOther: -80, secondOther: -240)
    case .welcome: TableOffsets(rival: -100, firstOther: -190, secondOther: -200)
    }
  }
}
