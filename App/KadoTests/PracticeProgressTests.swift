import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

struct PracticeProgressTests {
  @Test func practiceUsesAnIndependentShuffledCycleAcrossRestores() throws {
    var progress = PracticeProgress()
    for _ in 0..<5 {
      var seats = Set<Player>()
      for _ in 0..<4 {
        let expected = progress.seats.next.human
        let chosen = progress.deal(.shared(.strongest))
        #expect(expected == chosen)
        seats.insert(chosen)
        let encoded = try JSONEncoder().encode(progress)
        progress = try JSONDecoder().decode(PracticeProgress.self, from: encoded)
      }
      #expect(seats == Set(Player.allCases))
    }
  }

  @Test func practiceAndTheLadderRestoreDifferentBoardsAndSeeds() throws {
    var archive = Archive()
    var ranked = Match(table: archive.profile.nextTable, seed: 122)
    try ranked.play(#require(ranked.position.legalMoves().first))
    archive.match = ranked
    var progress = PracticeProgress()
    let levels = PracticeLevels.individual(
      next: .weakest, opposite: .strongest, previous: .strongestSearch)
    let human = progress.deal(levels)
    var practice = Match(practice: levels, human: human, seed: 333)
    for _ in 0..<13 { try practice.play(#require(practice.position.legalMoves().first)) }
    progress.save(practice)
    archive.practice = progress
    let encoded = try JSONEncoder().encode(archive)
    let copy = try JSONDecoder().decode(Archive.self, from: encoded)
    let restored = try #require(copy.practice?.paused)
    #expect(restored.practiceLevels == levels)
    #expect(restored.position == practice.position)
    #expect(restored.table == practice.table)
    #expect(restored.history == practice.history)
    #expect(restored.moveSeed == practice.moveSeed)
    #expect(restored.ratingEvidence == nil)
    #expect(copy.match?.practiceLevels == nil)
    #expect(copy.match?.history == ranked.history)
    #expect(copy.match?.seed == ranked.seed)
    #expect(copy.seatCycle == archive.seatCycle)
    #expect(Recovery(original: encoded).readable.practice?.paused?.history == practice.history)
  }

  @Test func invalidPracticeDataCannotDisplaceAValidRankedSave() throws {
    let ranked = Match(table: PlayerProfile().nextTable, seed: 19)
    let archive = Archive(match: ranked)
    let encoded = try JSONEncoder().encode(archive)
    let old = try JSONDecoder().decode(Archive.self, from: encoded)
    #expect(old.practice == nil)
    var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    json["practice"] = ["levels": 99]
    let damaged = try JSONSerialization.data(withJSONObject: json)
    let copy = try JSONDecoder().decode(Archive.self, from: damaged)
    #expect(copy.practice == nil)
    #expect(copy.match?.seed == 19)
    #expect(copy.profile == archive.profile)
    #expect(copy.seatCycle == archive.seatCycle)
  }
}
