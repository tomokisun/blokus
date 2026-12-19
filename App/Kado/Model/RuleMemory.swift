import KadoRules

struct RuleReminder: Equatable {
  let problem: RuleViolation
  let issued = ContinuousClock.now
}

enum RuleMemory: String, Codable, Sendable {
  case clear, opening, edge, corner, overlap

  mutating func attempt(_ problem: RuleViolation?) -> RuleViolation? {
    let prior = self
    self =
      switch problem {
      case .mustCoverStart: .opening
      case .sharesEdge: .edge
      case .missingCorner: .corner
      case .overlap: .overlap
      case .pieceAlreadyUsed, .gameOver, .outOfBounds, nil: .clear
      }
    return self != .clear && prior == self ? problem : nil
  }
}
