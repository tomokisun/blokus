import KadoAI
import KadoRules

public enum PracticeLevels: Codable, Equatable, Sendable {
  case shared(Level)
  case individual(next: Level, opposite: Level, previous: Level)

  public func table(for human: Player) -> ComputerTable {
    let next = human.next
    let opposite = next.next
    let previous = opposite.next
    let levels: (next: Level, opposite: Level, previous: Level)
    switch self {
    case .shared(let level): levels = (level, level, level)
    case .individual(let next, let opposite, let previous): levels = (next, opposite, previous)
    }
    if levels.next > levels.opposite, levels.next >= levels.previous {
      return ComputerTable(
        firstOther: levels.opposite, rival: levels.next, secondOther: levels.previous,
        seating: Seating(human: human, rival: next, firstOther: opposite, secondOther: previous))
    }
    if levels.previous > levels.opposite {
      return ComputerTable(
        firstOther: levels.next, rival: levels.previous, secondOther: levels.opposite,
        seating: Seating(human: human, rival: previous, firstOther: next, secondOther: opposite))
    }
    return ComputerTable(
      firstOther: levels.next, rival: levels.opposite, secondOther: levels.previous,
      seating: Seating(human: human))
  }

  public func setting(_ level: Level, for player: Player, human: Player) -> Self {
    guard player != human else { return self }
    switch self {
    case .shared:
      return .shared(level)
    case .individual(let next, let opposite, let previous):
      if player == human.next {
        return .individual(next: level, opposite: opposite, previous: previous)
      }
      if player == human.next.next {
        return .individual(next: next, opposite: level, previous: previous)
      }
      return .individual(next: next, opposite: opposite, previous: level)
    }
  }
}

extension Seating {
  fileprivate init(human: Player, rival: Player, firstOther: Player, secondOther: Player) {
    self.human = human
    self.rival = rival
    self.firstOther = firstOther
    self.secondOther = secondOther
  }
}
