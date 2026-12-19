import Foundation
import KadoRules
import Testing

@testable import Kado

struct RuleMemoryTests {
  static let mistakes: [RuleViolation] = [.mustCoverStart, .overlap, .sharesEdge, .missingCorner]

  @Test(arguments: mistakes)
  func onlyAnIndependentRepeatOfTheSameRuleCallsForAReminder(_ problem: RuleViolation) throws {
    var memory = RuleMemory.clear
    #expect(memory.attempt(problem) == nil)
    let data = try JSONEncoder().encode(memory)
    var resumed = try JSONDecoder().decode(RuleMemory.self, from: data)
    #expect(resumed.attempt(problem) == problem)
    for other in Self.mistakes where other != problem {
      #expect(resumed.attempt(other) == nil)
      #expect(resumed.attempt(problem) == nil)
    }
    for _ in 0..<1000 { _ = resumed.attempt(problem) }
    #expect(resumed.attempt(nil) == nil)
    #expect(resumed == .clear)
    #expect(resumed.attempt(problem) == nil)
  }

  @Test func staleMovesAndLeavingTheBoardDoNotTeachRules() throws {
    var memory = RuleMemory.clear
    for _ in 0..<3 {
      for other in [RuleViolation.pieceAlreadyUsed, .outOfBounds, .gameOver] {
        #expect(memory.attempt(other) == nil)
        #expect(memory == .clear)
      }
    }
    let bytes = try JSONEncoder().encode("unknown")
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(RuleMemory.self, from: bytes) }
  }
}
