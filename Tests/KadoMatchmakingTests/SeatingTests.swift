import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

struct SeatingTests {
  @Test func theWelcomeGameIsBlueThenEveryShuffledCycleIncludesEachColourOnce() throws {
    var random = RandomStream(seed: 8117)
    var cycle = SeatCycle()
    var previous = cycle.deal(using: &random)
    #expect(previous == Seating(human: .blue))
    var seen = Set<Seating>()
    for _ in 0..<128 {
      var dealt = Set<Player>()
      for _ in Player.allCases {
        let restored = try JSONDecoder().decode(SeatCycle.self, from: JSONEncoder().encode(cycle))
        #expect(restored == cycle)
        let seat = cycle.deal(using: &random)
        #expect(seat == restored.next)
        #expect(seat.human != previous.human)
        #expect(dealt.insert(seat.human).inserted)
        previous = seat
        seen.insert(seat)
      }
      #expect(dealt == Set(Player.allCases))
    }
    #expect(seen.count == 24)
  }

  @Test func impossibleCyclesAndOverlappingRolesCannotBeRestored() throws {
    let valid = #"{"human":1,"rival":0,"firstOther":2,"secondOther":3}"#
    let repeated = #"{"human":0,"rival":0,"firstOther":2,"secondOther":3}"#
    for (next, rest) in [(valid, [1]), (valid, [0, 3, 0]), (valid, [8]), (repeated, [2])] {
      let data = Data(#"{"next":\#(next),"remaining":\#(rest)}"#.utf8)
      #expect(throws: DecodingError.self) { try JSONDecoder().decode(SeatCycle.self, from: data) }
    }
  }
}
