import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Observation

enum Page { case home, game, result }
enum Panel: String, Identifiable {
  case instructions, settings, privacy
  var id: String { rawValue }
}
enum Lesson { case start, corner, edge }
enum SessionFailure: Int, Identifiable {
  case load, save, reset, computer
  var id: Int { rawValue }
}

@MainActor @Observable
final class GameModel {
  typealias Decision = @Sendable (Position, Level, UInt64) async throws -> Move?

  private(set) var profile: PlayerProfile
  private(set) var match: Match?
  private(set) var page: Page
  private(set) var skipping = false
  private(set) var failure: SessionFailure?
  private(set) var recovery: Recovery?
  private(set) var recoveryNote: String?
  var panel: Panel?
  #if DEBUG
    var previewMove: Move?
    var previewLifted = false
    @ObservationIgnored var capturePly: UInt64?
  #endif
  var preferences: Preferences {
    didSet { persist() }
  }

  @ObservationIgnored private let store: ArchiveStore
  @ObservationIgnored private let decide: Decision
  @ObservationIgnored private let paced: Bool
  @ObservationIgnored private var driver: Task<Void, Never>?
  @ObservationIgnored private var nextSeed: UInt64?
  private var active = true
  private var menuPresented = false
  private let skipLessons: Bool

  init(
    store: ArchiveStore = .live, archive: Archive? = nil, seed: UInt64? = nil,
    paced: Bool = true, skipLessons: Bool = false,
    decide: @escaping Decision = { position, level, seed in
      try await Opponent(level: level).chooseMove(in: position, seed: seed)
    }
  ) {
    self.store = store
    self.decide = decide
    self.paced = paced
    self.skipLessons = skipLessons
    nextSeed = seed
    let loaded: Archive
    switch archive.map(ArchiveStore.Reading.ready) ?? store.inspect() {
    case .ready(let available): loaded = available
    case .damaged(let issue):
      loaded = issue.readable
      recovery = issue
      failure = .load
    case .inaccessible:
      loaded = Archive()
      failure = .load
    }
    profile = loaded.profile
    match = loaded.match
    preferences = loaded.preferences
    page = loaded.match?.isOver == true ? .result : .home
  }

  var homeTable: ComputerTable { match?.table ?? profile.nextTable }
  var canPlay: Bool {
    page == .game && active && !menuPresented && failure == nil && match?.isOver == false
  }
  var humanTurn: Bool { canPlay && match?.position.turn == .blue }
  var humanOut: Bool { match?.position[.blue].isOut == true }
  var thinking: Player? {
    guard canPlay, let turn = match?.position.turn, turn != .blue else { return nil }
    return turn
  }

  var lesson: Lesson? {
    guard !skipLessons, profile.gamesPlayed == 0, humanTurn,
      let pieces = match?.position[.blue].inventory.piecesLeft
    else { return nil }
    return switch pieces {
    case 21: .start
    case 20: .corner
    case 19: .edge
    default: nil
    }
  }

  func play() {
    guard page != .game, failure == nil else { return }
    if match == nil || match?.isOver == true {
      match = Match(table: profile.nextTable, seed: nextSeed ?? UInt64.random(in: 0...UInt64.max))
      nextSeed = nil
      persist()
    }
    skipping = false
    page = .game
    restartDriver()
  }

  func home() {
    stopDriver()
    #if DEBUG
      capturePly = nil
    #endif
    if match?.isOver == true { match = nil }
    page = .home
    menuPresented = false
    skipping = false
    persist()
  }

  func setActive(_ value: Bool) {
    guard active != value else { return }
    active = value
    restartDriver()
  }

  func setMenu(_ presented: Bool) {
    guard menuPresented != presented else { return }
    menuPresented = presented
    restartDriver()
  }

  func resetProgress() {
    guard failure != .load else { return }
    stopDriver()
    do { try store.removeBackups() } catch {
      panel = nil
      failure = .reset
      return
    }
    profile = PlayerProfile()
    match = nil
    page = .home
    skipping = false
    menuPresented = false
    failure = nil
    persist()
  }

  func repairSave() {
    guard let recovery, failure == .load else { return }
    do {
      try store.repair(recovery)
      retry()
    } catch {
      recoveryNote = Words.repairFailed
    }
  }

  func leaveAfterComputerError() {
    guard failure == .computer else { return }
    failure = nil
    home()
  }

  func retry() {
    switch failure {
    case .load:
      switch store.inspect() {
      case .ready(let restored):
        profile = restored.profile
        match = restored.match
        page = match?.isOver == true ? .result : .home
        preferences = restored.preferences
        recovery = nil
        recoveryNote = nil
        failure = nil
      case .damaged(let issue):
        recovery = issue
        recoveryNote = Words.retryFailed
      case .inaccessible:
        recovery = nil
        recoveryNote = Words.retryFailed
      }
    case .save:
      failure = nil
      persist()
    case .reset: resetProgress()
    case .computer: failure = nil
    case nil: return
    }
    restartDriver()
  }

  @discardableResult
  func place(_ move: Move) -> Bool {
    guard humanTurn, apply(move) else { return false }
    restartDriver()
    return true
  }

  func resign() {
    guard page == .game, var current = match, !current.isOver else { return }
    stopDriver()
    current.settle(profile: &profile, resigning: true)
    match = current
    menuPresented = false
    page = .result
    persist()
  }

  func skipToResult() {
    guard page == .game, humanOut else { return }
    skipping = true
    restartDriver()
  }

  func waitForTurns() async { await driver?.value }

  private func persist() {
    guard failure != .load, failure != .reset else { return }
    do {
      try store.save(Archive(profile: profile, preferences: preferences, match: match))
    } catch {
      panel = nil
      failure = .save
    }
  }

  private func apply(_ move: Move) -> Bool {
    guard var current = match else { return false }
    do { try current.play(move) } catch { return false }
    if current.position.isFinished { current.settle(profile: &profile) }
    match = current
    persist()
    return true
  }

  private func stopDriver() {
    driver?.cancel()
    driver = nil
  }

  private func restartDriver() {
    stopDriver()
    guard page == .game, active, !menuPresented, failure == nil, !humanTurn else { return }
    #if DEBUG
      if let capturePly, capturePly == match?.moveSeed, !skipping { return }
    #endif
    driver = Task { [weak self] in
      do {
        try await self?.advance()
      } catch is CancellationError {
      } catch {
        if !Task.isCancelled { self?.failure = .computer }
      }
    }
  }

  private func advance() async throws {
    while let current = match, page == .game, active, !menuPresented, failure == nil {
      try Task.checkCancellation()
      if current.isOver {
        try await wait(.milliseconds(800))
        try Task.checkCancellation()
        page = .result
        return
      }
      guard let turn = current.position.turn, let level = current.table[turn] else { return }
      async let answer = decide(current.position, level, current.moveSeed)
      try await wait(humanOut ? .milliseconds(100) : preferences.speed.interval)
      let move = try await answer
      try Task.checkCancellation()
      guard let move, apply(move) else { throw InvalidReply() }
    }
  }

  private func wait(_ duration: Duration) async throws {
    if paced && !skipping { try await Task.sleep(for: duration) }
  }

  private struct InvalidReply: Error {}
}
