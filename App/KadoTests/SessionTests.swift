import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct SessionTests {
  private let start = Move(
    orientation: Piece.monomino.initialOrientation, origin: .init(row: 19, column: 0))

  @Test func threeNormalRepliesLeaveRoomForRenderingWithinFiveSeconds() {
    let normal = ComputerSpeed.normal.interval
    let fast = ComputerSpeed.fast.interval
    #expect(normal >= .milliseconds(800))
    #expect(normal * 3 < .seconds(5))
    #expect(fast >= .milliseconds(150))
    #expect(fast < normal)
  }

  @Test func headingDisclosesSharedPlacesInsteadOfClaimingAnOutrightWin() {
    let scores = Scores(blue: -30, yellow: -30, red: -30, green: -30)
    #expect(
      Words.heading(scores.place(of: .blue), shared: scores.sharesPlace(.blue)) == Words.jointFirst)
    #expect(Words.heading(.first) == Words.firstPlace)
    #expect(Words.heading(.second, shared: true) == Words.jointSecond)
    #expect(Words.heading(.third, shared: true) == Words.jointThird)
  }

  @Test func anUnchangedRatingCannotLookLikeASecondScoreOrAWinBonus() {
    var profile = PlayerProfile()
    let draw = Scores(blue: -30, yellow: -30, red: -30, green: -30)
    for _ in 0..<6 { profile.finish(draw, against: profile.nextTable) }
    let display = RatingDisplay(profile)
    #expect(display.change == 0)
    #expect(display.spokenValue.contains(Words.unchanged))
    #expect(RatingDisplay.formattedChange(0) == Words.zeroDelta)
  }

  @Test func theFirstFiveGamesShowProgressBeforeRevealingTheRating() {
    var profile = PlayerProfile()
    for _ in 0..<5 {
      profile.resign(against: profile.nextTable)
      #expect(RatingDisplay(profile).change == nil)
      #expect(RatingDisplay(profile).games == 0)
    }
    for count in 0..<5 {
      let display = RatingDisplay(profile)
      #expect(display.measuring)
      #expect(display.value == Words.progress(count, 5))
      profile.finish(
        Scores(blue: -8, yellow: -10, red: -11, green: -12), against: profile.nextTable)
    }
    let measured = RatingDisplay(profile)
    #expect(measured.measuring == false)
    #expect(measured.change != nil)
    #expect(measured.value == Int(profile.rating.rounded()).formatted())
  }

  @Test func aHumanMoveIsFollowedByThreeComputersAndAnAtomicResume() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ArchiveStore(file: directory.appending(path: "match.json"))
    let model = GameModel(store: store, seed: 195, paced: false)
    model.play()
    #expect(model.lesson == .start)
    #expect(model.place(start))
    #expect(model.thinking == .yellow)
    #expect(model.place(start) == false)
    #expect(try store.load().match?.history.count == 1)
    await model.waitForTurns()
    #expect(model.match?.history.map(\.player) == [.blue, .yellow, .red, .green])
    #expect(model.humanTurn)
    #expect(model.lesson == .corner)
    let restored = GameModel(store: store, paced: false)
    #expect(restored.page == .home)
    #expect(restored.homeTable == model.homeTable)
    restored.play()
    #expect(restored.match?.history == model.match?.history)
    #expect(restored.match?.position == model.match?.position)

    while restored.humanTurn {
      let move = try #require(restored.match?.position.legalMoves().first)
      #expect(restored.place(move))
      await restored.waitForTurns()
    }
    let match = try #require(restored.match)
    let scores = try #require(match.position.finalScores)
    #expect(restored.page == .result)
    #expect(Player.allCases.allSatisfy { match.position[$0].isOut })
    #expect(Player.allCases.contains { match.position[$0].hasPassed })
    var expected = PlayerProfile()
    let change = expected.finish(scores, against: match.table, analyses: match.decisions.completed)
    #expect(match.rank(of: .blue) == change.placement)
    #expect(match.finish?.previousRating == change.previous)
    #expect(restored.profile == expected)
    restored.inspectFinalBoard()
    #expect(restored.page == .finalBoard)
    #expect(!restored.place(start))
    restored.resign()
    restored.returnToResult()
    #expect(restored.page == .result)
    #expect(restored.profile == expected)
    #expect(restored.match?.position == match.position)
    let afterKill = GameModel(store: store)
    #expect(afterKill.page == .result)
    #expect(afterKill.profile == expected)
    #expect(afterKill.match?.position.finalScores == scores)
    afterKill.home()
    #expect(try store.load().match == nil)
    let upcoming = afterKill.nextTable
    afterKill.play()
    #expect(afterKill.match?.table == upcoming)
    #expect(upcoming == expected.nextTable.assigning(upcoming.seating))
    #expect(upcoming.human != .blue)
    #expect(afterKill.match?.position.turn == .blue)
    #expect(afterKill.lesson == nil)
    afterKill.home()
  }

  @Test func resigningOnlyRetiresTheLessonsAlreadyDemonstratedByLegalPlacements() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let store = ArchiveStore(file: file)
    let model = GameModel(store: store, paced: false)
    for _ in 0..<5 {
      model.play()
      await model.waitForTurns()
      #expect(model.lesson == .start)
      model.resign()
    }
    let restored = GameModel(store: store, paced: false)
    restored.play()
    await restored.waitForTurns()
    #expect(restored.lesson == .start)
    #expect(restored.teaches(.drag))
    #expect(restored.place(start, using: .drag))
    restored.resign()
    let next = GameModel(store: store, paced: false)
    next.play()
    await next.waitForTurns()
    #expect(next.lesson == nil)
    #expect(!next.teaches(.drag))
    #expect(next.teaches(.tap))
    #expect(try store.load().coaching?.lesson(for: 20) == .corner)
    next.resetProgress()
    next.play()
    #expect(next.lesson == .start)
  }

  @Test func goingHomeInterruptsThinkingAndResumingDoesNotRepeatBlue() async throws {
    let model = GameModel(store: .temporary, seed: 18)
    model.play()
    #expect(model.place(start))
    let table = model.homeTable
    model.home()
    try await Task.sleep(for: .milliseconds(500))
    #expect(model.match?.history.count == 1)
    #expect(model.thinking == nil)
    model.preferences.speed = .fast
    model.play()
    await model.waitForTurns()
    #expect(model.homeTable == table)
    #expect(model.match?.history.count == 4)
    #expect(model.humanTurn)
  }

  @Test func resigningDuringAComputerTurnSettlesOnceAndResetKeepsPreferences() async throws {
    let model = GameModel(store: .temporary)
    model.preferences.haptics = .off
    model.play()
    #expect(model.place(start))
    model.setMenu(true)
    model.resign()
    model.resign()
    #expect(model.page == .result)
    let match = try #require(model.match)
    #expect(match.rank(of: .blue) == .fourth)
    #expect(match.standings == [.blue])
    #expect(match.resultHeading == Words.resignResult)
    #expect(match.finish?.excludedFromMeasurement == true)
    #expect(match.rank(of: .red) == nil)
    #expect(match.position.finalScores == nil)
    #expect(match.finish?.resigned == true)
    #expect(model.profile.placements.fourth == 1)
    #expect(model.profile.rating == Double(PlayerProfile.startingLevel.elo))
    model.resetProgress()
    #expect(model.profile == PlayerProfile())
    #expect(model.match == nil)
    #expect(model.preferences.haptics == .off)
  }

  @Test func openingTheMenuPausesInputWithoutChangingTheLessonUnderneath() {
    let model = GameModel(store: .temporary)
    model.play()
    let before = model.lesson
    model.setMenu(true)
    #expect(!model.canPrepare)
    #expect(!model.place(start))
    #expect(model.lesson == before)
    model.setMenu(false)
    #expect(model.lesson == before)
    #expect(model.canPrepare)
  }

  @Test func pausingForTheMenuOrBackgroundNeverCommitsAStaleReply() async throws {
    let model = GameModel(store: .temporary, seed: 87)
    model.preferences.speed = .fast
    model.play()
    #expect(model.place(start))
    model.setMenu(true)
    try await Task.sleep(for: .milliseconds(220))
    #expect(model.match?.history.count == 1)
    model.setMenu(false)
    model.setActive(false)
    try await Task.sleep(for: .milliseconds(220))
    #expect(model.match?.history.count == 1)
    model.setActive(true)
    await model.waitForTurns()
    #expect(model.match?.history.map(\.player) == [.blue, .yellow, .red, .green])
  }

  @Test func aSavedMatchWithAnInvalidMoveIsPreservedUntilAnExplicitReset() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "session.json")
    let store = ArchiveStore(file: file)
    var game = Match(table: PlayerProfile().nextTable, seed: 47)
    try game.play(start)
    try store.save(Archive(match: game))
    let original = try Data(contentsOf: file)
    var json = try #require(try JSONSerialization.jsonObject(with: original) as? [String: Any])
    var match = try #require(json["match"] as? [String: Any])
    let badMove = Move(
      orientation: Piece.monomino.initialOrientation, origin: Cell(row: 5, column: 3))
    let record = try JSONEncoder().encode(GameRecord(moves: [badMove]))
    match["record"] = try JSONSerialization.jsonObject(with: record)
    json["match"] = match
    let broken = try JSONSerialization.data(withJSONObject: json)
    try broken.write(to: file, options: .atomic)
    let model = GameModel(store: store)
    #expect(model.failure == .load)
    model.play()
    #expect(try Data(contentsOf: file) == broken)
    model.retry()
    model.retry()
    model.resetProgress()
    #expect(model.failure == .load)
    #expect(model.recovery?.damaged == [.match])
    #expect(try Data(contentsOf: file) == broken)
    model.repairSave()
    #expect(try store.load().match == nil)
    #expect(model.failure == nil)
    model.play()
    #expect(model.humanTurn)
  }
}
