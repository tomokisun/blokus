import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

struct PracticeLevelsTests {
  @Test(arguments: Player.allCases)
  func oneChoiceAppliesToAllThreeComputersAtEveryLevel(human: Player) {
    for level in Level.allCases {
      let table = PracticeLevels.shared(level).table(for: human)
      #expect(table[human] == nil)
      #expect(table.computers.count == 3)
      #expect(table.computers.allSatisfy { table[$0] == level })
      #expect(!table.uniqueLeader)
    }
  }

  @Test(arguments: Player.allCases)
  func aSingleChangeFollowsTheSelectedColourAndMarksAStrongestOpponent(human: Player) throws {
    for chosen in Player.allCases where chosen != human {
      let levels = PracticeLevels.individual(next: .weakest, opposite: .weakest, previous: .weakest)
        .setting(.strongest, for: chosen, human: human)
      let copy = try JSONDecoder().decode(PracticeLevels.self, from: JSONEncoder().encode(levels))
      #expect(copy == levels)
      let table = copy.table(for: human)
      #expect(table.human == human)
      #expect(table.rivalSeat == chosen)
      #expect(table[chosen] == .strongest)
      #expect(table.firstOther == .weakest)
      #expect(table.secondOther == .weakest)
      #expect(copy.setting(.weakest, for: human, human: human) == copy)
    }
  }

  @Test(arguments: Player.allCases)
  func aNewHumanColourKeepsTheThreeLevelsInClockwiseOrder(human: Player) {
    let levels = PracticeLevels.individual(
      next: .strongestSearch, opposite: .weakest, previous: .strongest)
    let table = levels.table(for: human)
    #expect(table[human.next] == .strongestSearch)
    #expect(table[human.next.next] == .weakest)
    #expect(table[human.next.next.next] == .strongest)
    let tied = levels.setting(.strongest, for: human.next, human: human).table(for: human)
    #expect(tied.rival == .strongest)
    #expect(!tied.uniqueLeader)
  }
}
