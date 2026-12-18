import Foundation
import KadoMatchmaking

struct RatingDisplay: Equatable {
  let score: Int?
  let previous: Int?
  let games: Int

  init(_ profile: PlayerProfile, previousRating: Double? = nil) {
    games = profile.measuringProgress
    score = profile.shownRating.flatMap { Int(exactly: $0.rounded()) }
    previous = (profile.lastChange?.previous ?? previousRating).flatMap {
      Int(exactly: $0.rounded())
    }
  }

  var measuring: Bool { score == nil }
  var caption: String { measuring ? Words.measuring : Words.rating }

  var value: String {
    score?.formatted() ?? Words.progress(games, PlayerProfile.measuringGames)
  }

  var change: Int? {
    guard let score, let previous else { return nil }
    let (difference, overflow) = score.subtractingReportingOverflow(previous)
    return overflow ? nil : difference
  }

  var spokenValue: String {
    guard let change else { return [caption, value].joined(separator: ", ") }
    return [
      value, Words.ratingChange,
      change.formatted(.number.sign(strategy: .always(includingZero: false))),
    ].joined(separator: ", ")
  }
}
