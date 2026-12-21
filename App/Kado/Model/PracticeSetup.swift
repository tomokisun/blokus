import KadoAI
import KadoMatchmaking
import KadoRules
import Observation

@MainActor @Observable
final class PracticeSetup: Identifiable {
  enum Scope: CaseIterable { case shared, individual }

  let human: Player
  private(set) var selected: Player
  private(set) var scope: Scope
  private var shared: Level
  private var separate: PracticeLevels?

  init(human: Player, levels: PracticeLevels) {
    self.human = human
    selected = human.next
    switch levels {
    case .shared(let level):
      shared = level
      scope = .shared
    case .individual(let next, _, _):
      shared = next
      separate = levels
      scope = .individual
    }
  }

  var levels: PracticeLevels {
    if scope == .individual, let separate { return separate }
    return .shared(shared)
  }

  var table: ComputerTable { levels.table(for: human) }
  var selection: Level { table[selected] ?? shared }

  func setScope(_ choice: Scope) {
    if choice == .individual, separate == nil {
      separate = .individual(next: shared, opposite: shared, previous: shared)
    }
    scope = choice
  }

  func select(_ player: Player) {
    guard player != human else { return }
    setScope(.individual)
    selected = player
  }

  func choose(_ level: Level) {
    switch scope {
    case .shared:
      shared = level
    case .individual:
      separate = levels.setting(level, for: selected, human: human)
    }
  }
}
