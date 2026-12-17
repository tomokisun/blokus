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
    0.0, 0.016, 0.087, 0.162, 0.218, 0.264, 0.305, 0.350, 0.392, 0.432,
    0.479, 0.523, 0.572, 0.626, 0.694, 0.721, 0.755, 0.811, 0.890, 1.0,
  ]
  private static let widths = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 4, 7, 16]
}
