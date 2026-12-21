import Foundation
import KadoMatchmaking
import KadoRules

struct PracticeProgress: Sendable {
  private(set) var levels: PracticeLevels = .shared(.strongest)
  private(set) var seats: SeatCycle
  private(set) var paused: Match?

  init() {
    var random = SystemRandomNumberGenerator()
    let previous = Player.allCases.randomElement(using: &random) ?? .blue
    seats = SeatCycle(after: previous, using: &random)
  }

  mutating func deal(_ choice: PracticeLevels) -> Player {
    levels = choice
    paused = nil
    var random = SystemRandomNumberGenerator()
    return seats.deal(using: &random).human
  }

  mutating func save(_ match: Match) {
    guard let chosen = match.practiceLevels else { return }
    levels = chosen
    paused = match.isOver ? nil : match
  }

  func saving(_ match: Match?) -> Self {
    guard let match else { return self }
    var snapshot = self
    snapshot.save(match)
    return snapshot
  }
}

extension PracticeProgress: Codable {
  private enum CodingKeys: CodingKey {
    case levels, seats, continuation
  }

  private struct Continuation: Codable {
    let seed: UInt64
    let record: GameRecord
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    levels = try fields.decode(PracticeLevels.self, forKey: .levels)
    seats = try fields.decode(SeatCycle.self, forKey: .seats)
    if let saved = try fields.decodeIfPresent(Continuation.self, forKey: .continuation) {
      var match = Match(practice: levels, human: saved.record.human, seed: saved.seed)
      for move in saved.record.moves { try match.play(move) }
      paused = match
    }
  }

  func encode(to encoder: any Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    try fields.encode(levels, forKey: .levels)
    try fields.encode(seats, forKey: .seats)
    if let paused {
      try fields.encode(
        Continuation(seed: paused.seed, record: paused.game.record), forKey: .continuation)
    }
  }
}
