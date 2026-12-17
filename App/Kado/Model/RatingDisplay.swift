import Foundation
import KadoMatchmaking

struct RatingDisplay: Equatable {
  static let sampleCount = 5
  let score: Int
  let games: Int

  init(_ profile: PlayerProfile) {
    score = Int(profile.rating.rounded())
    games = profile.gamesPlayed
  }

  var measuring: Bool { games < Self.sampleCount }
  var caption: String { measuring ? Words.measuring : Words.rating }

  var value: String {
    measuring ? Words.progress(games, Self.sampleCount) : score.formatted()
  }

  var spokenValue: String { [caption, value].joined(separator: ", ") }
}
