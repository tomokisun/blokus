import Foundation
import KadoRules
import Testing

@testable import Kado

@MainActor
struct CoachingTests {
  @Test(arguments: [PlacementMethod.tap, .locator])
  func threeDragPlacementsLeaveTheOtherTechniquesToLearnSeparately(_ first: PlacementMethod) throws
  {
    var coaching = Coaching()
    for left in [20, 19, 18] { coaching.placed(remaining: left, using: .drag) }
    #expect(coaching.lesson(for: 21) == nil)
    #expect(coaching.teaches(.drag) == false)
    let restored = try JSONDecoder().decode(Coaching.self, from: JSONEncoder().encode(coaching))
    #expect(restored.teaches(.tap))
    #expect(restored.teaches(.locator))
    coaching.placed(remaining: 17, using: first)
    #expect(coaching.teaches(first) == false)
    #expect(coaching.teaches(first == .tap ? .locator : .tap))
  }

  @Test func theOldGuideSetsLoadAndRepeatedSuccessesNeverGrowTheChecklist() throws {
    let legacy = Data(#"{"lessons":["corner","start"],"methods":["drag"]}"#.utf8)
    var guide = try JSONDecoder().decode(Coaching.self, from: legacy)
    #expect(guide.lesson(for: 21) == nil)
    #expect(guide.lesson(for: 20) == nil)
    #expect(guide.lesson(for: 19) == .edge)
    for _ in 0..<100 {
      for method in PlacementMethod.allCases { guide.placed(remaining: 18, using: method) }
    }
    let encoded = try JSONEncoder().encode(guide)
    let fields = try JSONDecoder().decode([String: [String]].self, from: encoded)
    #expect(fields["methods"]?.count == PlacementMethod.allCases.count)
    #expect(fields["lessons"]?.count == Lesson.allCases.count)
  }

  @Test func adjustingALocatedPieceStillCountsAsTheLocatorAndATapStartsAFreshPath() throws {
    let position = Position()
    let draft = PlacementModel()
    draft.select(.domino, in: position)
    draft.cycle(PlayOptions(position), side: 355)
    draft.step(.right)
    draft.rotate(in: position)
    #expect(draft.candidate == nil)
    #expect(draft.method == .locator)
    draft.target(.init(row: 19, column: 0), in: position)
    #expect(draft.method == .tap)
    #expect(draft.inspect(.init(row: 8, column: 8), in: position))
    #expect(draft.method == .locator)
  }

  @Test func aRejectedDropAndAnAbandonedPreviewNeverRetireAGuide() {
    let model = GameModel(store: .temporary)
    model.play()
    let draft = PlacementModel()
    draft.select(.monomino, in: Position())
    draft.target(.init(row: 10, column: 9), in: Position())
    draft.commit(to: model, side: 355)
    draft.cycle(PlayOptions(Position()), side: 355)
    draft.cancel()
    #expect(model.teaches(.tap))
    #expect(model.teaches(.locator))
  }
}
