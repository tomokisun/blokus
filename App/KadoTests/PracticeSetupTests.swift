import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor struct PracticeSetupTests {
  @Test(arguments: Player.allCases)
  func switchingBetweenSharedAndSeparateChoicesPreservesBothUntilPlay(_ human: Player) {
    let setup = PracticeSetup(human: human, levels: .shared(.weakest))
    setup.choose(.strongest)
    #expect(setup.scope == .shared)
    #expect(setup.table.computers.allSatisfy { setup.table[$0] == .strongest })
    setup.select(human)
    #expect(setup.scope == .shared)
    setup.select(human.next.next)
    #expect(setup.scope == .individual)
    #expect(setup.selection == .strongest)
    setup.choose(.strongestSearch)
    setup.select(human.next)
    setup.choose(.weakest)
    setup.select(human)
    #expect(setup.selected == human.next)
    let separate = PracticeLevels.individual(
      next: .weakest, opposite: .strongestSearch, previous: .strongest)
    #expect(setup.levels == separate)
    setup.setScope(.shared)
    #expect(setup.levels == .shared(.strongest))
    setup.setScope(.individual)
    #expect(setup.levels == separate)
    #expect(setup.selection == .weakest)
  }
}
