import KadoRules

struct PlayingStyle {
  let skill: Double
  let temperature: Double
  let sampleLimit: Int
  let width: Int

  init(level: Level, random: inout RandomStream) {
    let progress = Double(level.rawValue - 1) / 19
    let oversight = random.unit() < 0.16 * (1 - progress)
    let attention = oversight ? progress * 0.50 : progress
    skill = min(1, attention * 1.34)
    temperature = 0.08 + 1.30 * (1 - attention)
    sampleLimit = attention >= 0.6 ? Int.max : 24 + Int(440 * attention)
    width = oversight ? 1 : Self.widths[level.rawValue - 1]
  }

  private static let widths = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 3, 5, 7, 10, 16]
}
