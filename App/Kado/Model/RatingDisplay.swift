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

  static func formattedChange(_ change: Int) -> String {
    change == 0 ? Words.zeroDelta : change.formatted(.number.sign(strategy: .always()))
  }

  var spokenValue: String {
    guard let change else { return [caption, value].joined(separator: Words.listSeparator) }
    return [
      value, Words.ratingChange,
      change == 0 ? Words.unchanged : Self.formattedChange(change),
    ].joined(separator: Words.listSeparator)
  }
}

struct RatingFrame: Equatable {
  let rating: Int
  let delta: Int

  init(previous: Int, change: Int, amount: Double) {
    let range = min(0, change)...max(0, change)
    let bounded = min(Double(range.upperBound), max(Double(range.lowerBound), amount))
    delta = Int(exactly: bounded.rounded()) ?? change
    rating = previous + delta
  }
}
