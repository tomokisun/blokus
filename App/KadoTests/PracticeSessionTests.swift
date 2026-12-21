import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Testing

@testable import Kado

@MainActor
struct PracticeSessionTests {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private var store: ArchiveStore { ArchiveStore(file: folder.appending(path: "state.json")) }

  private func bytes(_ profile: PlayerProfile) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try encoder.encode(profile)
  }

  private func makeGame(
    _ availability: PracticeAvailability = .available, archive: Archive? = nil
  ) -> GameModel {
    let analyser = MoveAnalyser(identifier: GamePerformance.analyserID) { _ in
      Issue.record("Practice scheduled a rating analysis")
      throw CancellationError()
    }
    return GameModel(
      store: store, archive: archive, seed: 351, paced: false,
      analyser: analyser, practiceAccess: PracticeAccess(availability)
    ) { position, _, _ in position.legalMoves().first }
  }

  private func start(_ model: GameModel) async throws {
    model.openPractice()
    let setup = try #require(model.practiceSetup)
    let human = setup.human
    setup.choose(.strongest)
    setup.select(human.next)
    setup.choose(.weakest)
    model.startPractice(setup)
    let match = try #require(model.match)
    #expect(match.isPractice)
    #expect(match.human == human)
    #expect(match.table[human.next] == .weakest)
    #expect(match.table[human.next.next] == .strongest)
    #expect(match.table[human.next.next.next] == .strongest)
    await model.waitForTurns()
    #expect(model.humanTurn)
  }

  private func move(_ model: GameModel) async throws {
    let game = try #require(model.match)
    let legal = try #require(game.position.legalMoves().first)
    try #require(model.place(game.perspective.screen(legal)))
    await model.waitForTurns()
  }

  @Test(arguments: [0, 2, 5, 8])
  func completedAndResignedPracticeNeverChangeEvenOneProfileByte(_ completed: Int) async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var archive = Archive()
    for _ in 0..<completed {
      let scores = Scores(blue: 4, yellow: -17, red: -21, green: -15)
      archive.profile.finish(scores, against: archive.profile.nextTable)
    }
    if completed > 0 {
      for _ in 0..<2 { archive.profile.resign(against: archive.profile.nextTable) }
    }
    let initial = try bytes(archive.profile)
    let model = makeGame(archive: archive)
    let table = model.nextTable
    try await start(model)
    var moves = 0
    while model.humanTurn {
      try await move(model)
      moves += 1
      try #require(moves <= 21)
    }
    #expect(moves >= 8)
    #expect(model.page == .result)
    #expect(model.match?.position.finalScores != nil)
    #expect(model.match?.ratingEvidence == nil)
    #expect(model.match?.finish?.previousRating == nil)
    #expect(try bytes(model.profile) == initial)
    #expect(try bytes(store.load().profile) == initial)
    #expect(model.nextTable == table)
    let seats = try #require(model.match?.practiceLevels)
    let preview = model.rematchTable
    model.play()
    await model.waitForTurns()
    #expect(model.match?.practiceLevels == seats)
    #expect(model.match?.table == preview)
    for _ in 0..<8 { try await move(model) }
    model.resign()
    #expect(model.page == .result)
    #expect(model.match?.finish?.resigned == true)
    #expect(model.match?.resultHeading == Words.resigned)
    #expect(model.match?.standings == [])
    #expect(try bytes(model.profile) == initial)
    model.home()
    #expect(model.match == nil)
    #expect(!model.hasPausedPractice)
    let saved = try store.load()
    #expect(saved.seatCycle == archive.seatCycle)
    #expect(try bytes(saved.profile) == initial)
    #expect(saved.match == nil)
    #expect(saved.practice?.paused == nil)
    #expect(makeGame().nextTable == table)
  }

  @Test func practiceResumesAfterTerminationWithoutReplacingAPausedLadderGame() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var archive = Archive()
    let table = archive.profile.nextTable
    var ranked = Match(table: table, seed: 661)
    for _ in 0..<5 { try ranked.play(#require(ranked.position.legalMoves().first)) }
    archive.match = ranked
    let model = makeGame(archive: archive)
    let next = model.nextTable
    try await start(model)
    try await move(model)
    let game = try #require(model.match)
    model.setActive(false)
    let saved = try store.load()
    #expect(saved.match?.history == ranked.history)
    #expect(saved.practice?.paused?.history == game.history)
    #expect(saved.seatCycle == archive.seatCycle)

    let unavailable = makeGame(.unavailable)
    #expect(!unavailable.canPractice)
    #expect(!unavailable.hasPausedPractice)
    #expect(unavailable.homeTable == ranked.table)
    unavailable.openPractice()
    unavailable.startPractice(PracticeSetup(human: .blue, levels: .shared(.strongest)))
    #expect(unavailable.page == .home)
    #expect(unavailable.practiceSetup == nil)
    #expect(unavailable.match?.history == ranked.history)
    unavailable.preferences.speed = .fast

    let resumed = makeGame()
    #expect(resumed.hasPausedPractice)
    resumed.openPractice()
    #expect(resumed.match?.history == game.history)
    #expect(resumed.match?.table == game.table)
    #expect(resumed.match?.moveSeed == game.moveSeed)
    #expect(resumed.match?.ratingEvidence == nil)
    resumed.resign()
    resumed.home()
    #expect(resumed.homeTable == ranked.table)
    #expect(resumed.match?.history == ranked.history)
    #expect(resumed.nextTable == next)
    #expect(try bytes(store.load().profile) == bytes(archive.profile))
    #expect(try store.load().match?.decisions.pending.count == ranked.decisions.pending.count)
  }

  @Test func cancelDoesNotConsumeAColourAndResetClearsBothSaveSlots() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let model = makeGame()
    model.openPractice()
    let first = try #require(model.practiceSetup)
    model.practiceSetup = nil
    model.openPractice()
    #expect(model.practiceSetup?.human == first.human)
    model.startPractice(first)
    #expect(model.page == .home)
    model.practiceSetup = nil
    try await start(model)
    model.home()
    #expect(model.hasPausedPractice)
    model.resetProgress()
    #expect(!model.hasPausedPractice)
    let clean = try store.load()
    #expect(clean.practice == nil)
    #expect(clean.match == nil)
    #expect(clean.profile == PlayerProfile())
    #expect(clean.seatCycle.next.human == .blue)
  }
}
