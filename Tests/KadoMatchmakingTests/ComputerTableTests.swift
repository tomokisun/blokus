import Foundation
import KadoAI
import KadoRules
import Testing

@testable import KadoMatchmaking

struct ComputerTableTests {
  @Test func eachSeatUsesItsNearestMeasuredLevelAndTiesFavorTheEasierOne() throws {
    let scale = try #require(LevelScale(ratings: (0..<20).map { 800 + $0 * 60 }))
    let offsets = TableOffsets(rival: 70, yellow: -90, green: -121)
    let table = scale.table(at: 1100, offsets: offsets)
    #expect(table[.blue] == nil)
    #expect(table.yellow.rawValue == 4)
    #expect(table[.red]?.rawValue == 7)
    #expect(table.green.rawValue == 4)
    #expect(table[ComputerTable.rivalSeat] == table.rival)
    #expect(scale.closest(to: -200) == .weakest)
    #expect(scale.closest(to: 4000) == .strongest)
    let data = try JSONEncoder().encode(table)
    #expect(try JSONDecoder().decode(ComputerTable.self, from: data) == table)
  }

  @Test func incompleteUnanchoredOrNonIncreasingRatingsAreRejected() {
    #expect(LevelScale(ratings: [800, 900]) == nil)
    #expect(LevelScale(ratings: Array(900..<920)) == nil)
    #expect(LevelScale(ratings: Array(repeating: 800, count: 20)) == nil)
    #expect(LevelScale(ratings: Array(800..<819) + [808]) == nil)
  }
}
