struct PlayingStyle {
  let skill: Double
  let temperature: Double
  let sampleLimit: Int
  let width: Int

  init(level: Level, random: inout RandomStream) {
    let index = level.rawValue - 1
    let progress = Self.attention[index]
    let oversight = random.unit() < 0.16 * (1 - progress)
    let focus = oversight ? progress * 0.50 : progress
    skill = min(1, focus * 1.34)
    temperature = level == .weakest ? 0.65 : 0.08 + 1.30 * (1 - focus)
    sampleLimit = focus >= 0.6 ? Int.max : 24 + Int(440 * focus)
    let immediate = level.rawValue == 16 && random.unit() < 0.52
    width = oversight || immediate ? 1 : Self.widths[index]
  }

  private static let attention = [
    0.0, 0.013, 0.088, 0.150, 0.207, 0.254, 0.301, 0.343, 0.384, 0.425,
    0.462, 0.506, 0.557, 0.610, 0.675, 0.703, 0.735, 0.789, 0.871, 1.0,
  ]
  private static let widths = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 3, 6, 16]
}
