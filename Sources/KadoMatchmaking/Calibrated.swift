extension LevelScale {
  static let calibrated = LevelScale(
    ratings: [
      800, 854, 917, 970, 1041, 1099, 1156, 1218, 1282, 1337,
      1403, 1468, 1520, 1578, 1633, 1688, 1749, 1820, 1908, 1995,
    ])!
}

extension TableMode {
  public var offsets: TableOffsets {
    switch self {
    case .normal: TableOffsets(rival: 110, yellow: -100, green: -30)
    case .relief: TableOffsets(rival: 50, yellow: -80, green: -260)
    case .welcome: TableOffsets(rival: -150, yellow: -190, green: -190)
    }
  }
}
