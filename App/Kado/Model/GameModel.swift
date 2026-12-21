import Foundation
import KadoAI
import KadoMatchmaking
import KadoRules
import Observation

enum Page { case home, game, result, finalBoard }
enum Panel: String, Identifiable {
  case instructions, settings, privacy
  var id: String { rawValue }
}
enum SessionFailure: Int, Identifiable {
  case load, save, reset, computer
  var id: Int { rawValue }
}

@MainActor @Observable
final class GameModel {
  typealias Decision = @Sendable (Position, Level, UInt64) async throws -> Move?

  let haptics: Haptics
  let practiceAccess: PracticeAccess
  var practiceSetup: PracticeSetup?
  private var practice: PracticeProgress?
  @ObservationIgnored private var playingPractice: Match?
  private(set) var profile: PlayerProfile
  @ObservationIgnored private var savedMatch: Match?
  private(set) var match: Match? {
    get {
      access(keyPath: \.match)
      return playingPractice ?? savedMatch
    }
    set {
      withMutation(keyPath: \.match) {
        if let newValue, newValue.isPractice {
          playingPractice = newValue
        } else {
          playingPractice = nil
          savedMatch = newValue
        }
      }
    }
  }
  private(set) var draft: PlacementModel {
    didSet { bindDraft() }
  }
  private(set) var page: Page {
    didSet {
      landing = nil
      haptics.cancelPending()
      syncHaptics()
    }
  }
  private(set) var thinkingSnapshot: ThinkingSnapshot?
  private(set) var chosenReply: Move?
  private(set) var hurrying = false
  private(set) var skipping = false
  private(set) var entrance: BoardEntry?
  private(set) var clearing = false
  @ObservationIgnored private var nextGame: Task<Void, Never>?
  @ObservationIgnored private var revealedResult: UUID?
  @ObservationIgnored private var landing: Landing?

  private struct Landing {
    let game: UUID
    let ply: Ply
    let retired: [Player]
    let lessonCompleted: Bool
  }

  func beginReveal(for id: UUID) -> Bool {
    guard match?.id == id, revealedResult != id else { return false }
    revealedResult = id
    return true
  }
  private(set) var failure: SessionFailure?
  private(set) var recovery: Recovery?
  private(set) var recoveryNote: String?
  var panel: Panel?
  #if DEBUG
    var tableOverride: ComputerTable?
    var forcedHuman: Player?
    @ObservationIgnored private var practiceSeed: UInt64?
    var previewMove: Move?
    var previewLifted = false
    var runningScenario = false
    @ObservationIgnored var capturePly: UInt64?
    @ObservationIgnored private var heldDecision: AsyncStream<Void>.Continuation?

    private func pauseForCapture(_ seed: UInt64) async throws {
      guard capturePly == seed, !skipping, !hurrying else { return }
      let signal = AsyncStream<Void>.makeStream()
      heldDecision = signal.continuation
      for await _ in signal.stream { break }
      try Task.checkCancellation()
    }

    private func releaseCapture() {
      heldDecision?.finish()
      heldDecision = nil
    }
  #endif
  var preferences: Preferences {
    didSet {
      if preferences.haptics != oldValue.haptics { syncHaptics() }
      if preferences != oldValue { haptics.play(.setting) }
      persist()
    }
  }

  @ObservationIgnored private let store: ArchiveStore
  @ObservationIgnored private var latestSave: UUID?
  @ObservationIgnored private let decide: Decision?
  @ObservationIgnored private let paced: Bool
  @ObservationIgnored private let analyser: MoveAnalyser
  @ObservationIgnored private var analysisWorker: Task<Void, Never>?
  @ObservationIgnored private var driver: Task<Void, Never>?
  @ObservationIgnored private var presentationDelay: Task<Void, Never>?
  @ObservationIgnored private var nextSeed: UInt64?
  @ObservationIgnored private var turnClock = TurnClock()
  private var active = true
  private var menuPresented = false
  private let skipLessons: Bool
  private var coaching: Coaching
  private var seatCycle: SeatCycle

  init(
    store: ArchiveStore = .live, archive: Archive? = nil, seed: UInt64? = nil,
    paced: Bool = true, skipLessons: Bool = false,
    analyser: MoveAnalyser = .reference, haptics: Haptics = Haptics(),
    practiceAccess: PracticeAccess = .launch, decide: Decision? = nil
  ) {
    self.store = store
    self.practiceAccess = practiceAccess
    #if DEBUG
      practiceSeed = seed
    #endif
    self.haptics = haptics
    self.decide = decide
    self.analyser = analyser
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
    seatCycle = loaded.seatCycle
    practice = loaded.practice
    coaching = Coaching(restoring: loaded)
    profile = loaded.profile
    savedMatch = loaded.match
    draft = PlacementModel(
      human: loaded.match?.human ?? loaded.seatCycle.next.human, haptics: haptics,
      habits: loaded.habits)
    preferences = loaded.preferences
    page = loaded.match?.isOver == true ? .result : .home
    bindDraft()
  }

  private func bindDraft() {
    draft.saveHabits = { [weak self] in self?.persist() }
  }

  func syncHaptics() {
    haptics.configure(preferences.haptics, active: active, inGame: page == .game)
  }

  var nextTable: ComputerTable {
    #if DEBUG
      let seating = forcedHuman.map { Seating(human: $0) } ?? seatCycle.next
      return (tableOverride ?? profile.nextTable).assigning(seating)
    #else
      return profile.nextTable.assigning(seatCycle.next)
    #endif
  }

  var homeTable: ComputerTable { match?.table ?? nextTable }
  var canPlay: Bool {
    page == .game && active && !menuPresented && failure == nil && match?.isOver == false
      && match?.awaitingSettlement == false
  }
  var canPrepare: Bool { canPlay && !humanOut }
  var planning: Bool { canPrepare && match?.isHumanTurn == false }
  var humanTurn: Bool { canPlay && match?.isHumanTurn == true }
  var humanOut: Bool { match?.humanState.isOut == true }
  var thinking: Player? {
    guard canPlay, let match, let turn = match.position.turn, turn != match.human else {
      return nil
    }
    return turn
  }

  private var showingGuidance: Bool {
    !skipLessons && page == .game && match?.isHumanTurn == true
      && match?.awaitingSettlement == false
  }

  var lesson: Lesson? {
    guard showingGuidance, let pieces = match?.humanState.inventory.piecesLeft
    else { return nil }
    return coaching.lesson(for: pieces)
  }

  func teaches(_ method: PlacementMethod) -> Bool {
    showingGuidance && coaching.teaches(method)
  }

  func playAgain() {
    guard page == .result, !clearing, active, failure == nil else { return }
    haptics.play(.playAgain)
    clearing = true
    #if DEBUG
      MotionTrace.current?.mark("clear", .travel)
    #endif
    nextGame = Task { [weak self] in
      do { try await Task.sleep(for: Rhythm.clearing) } catch { return }
      guard let self, page == .result, clearing, active else { return }
      play()
    }
  }

  private func cancelRematch() {
    nextGame?.cancel()
    nextGame = nil
    clearing = false
  }

  func play(from frame: CGRect? = nil) {
    guard page == .home || page == .result, failure == nil, practiceSetup == nil else { return }
    if let levels = playingPractice?.practiceLevels {
      dealPractice(levels, from: nil)
      return
    }
    guard profile.canRecordGame else {
      if case .damaged(let issue) = store.inspect(reservingGame: true) { recovery = issue }
      failure = .load
      return
    }
    let newGame = match == nil || match?.isOver == true
    if page == .result {
      entrance = BoardEntry(source: .again, origin: .zero)
    } else {
      entrance = frame.map { BoardEntry(source: newGame ? .play : .resume, origin: $0) }
      if frame != nil { haptics.play(.play) }
    }
    nextGame = nil
    clearing = false
    if newGame {
      turnClock = TurnClock()
      draft = PlacementModel(human: nextTable.human, haptics: haptics, habits: draft.habits)
      match = Match(table: nextTable, seed: nextSeed ?? UInt64.random(in: 0...UInt64.max))
      nextSeed = nil
      var random = SystemRandomNumberGenerator()
      seatCycle.deal(using: &random)
      #if DEBUG
        if let match {
          NeuralTrace.record("dealt human=\(match.human) rival=\(match.table.rivalSeat)")
        }
      #endif
      persist()
    }
    skipping = false
    page = .game
    restartDriver()
  }

  func inspectFinalBoard() {
    guard page == .result, match?.isOver == true, match?.history.isEmpty == false else { return }
    page = .finalBoard
  }

  func returnToResult() {
    guard page == .finalBoard else { return }
    page = .result
  }

  func home() {
    cancelRematch()
    entrance = nil
    stopDriver()
    stopAnalysis()
    #if DEBUG
      capturePly = nil
    #endif
    draft.cancel()
    turnClock = TurnClock()
    if let playingPractice {
      practice?.save(playingPractice)
      match = savedMatch
      draft = PlacementModel(
        human: savedMatch?.human ?? nextTable.human, haptics: haptics, habits: draft.habits)
    } else if match?.isOver == true {
      match = nil
    }
    page = .home
    menuPresented = false
    skipping = false
    persist()
  }

  func setActive(_ value: Bool) {
    guard active != value else { return }
    active = value
    syncHaptics()
    if active {
      restartDriver()
    } else {
      stopDriver()
      stopAnalysis()
      cancelRematch()
      draft.interruptInput()
      store.waitForWrites()
    }
  }

  func setMenu(_ presented: Bool) {
    guard menuPresented != presented else { return }
    if presented {
      draft.interruptInput()
      haptics.cancelPending()
    }
    menuPresented = presented
    restartDriver()
  }

  func resetProgress() {
    guard failure != .load else { return }
    cancelRematch()
    entrance = nil
    stopDriver()
    stopAnalysis()
    do { try store.removeBackups() } catch {
      panel = nil
      failure = .reset
      return
    }
    profile = PlayerProfile()
    practiceSetup = nil
    practice = nil
    turnClock = TurnClock()
    seatCycle = SeatCycle()
    draft = PlacementModel(human: seatCycle.next.human, haptics: haptics)
    coaching = Coaching()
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
      switch store.inspect(reservingGame: true) {
      case .ready(let restored):
        seatCycle = restored.seatCycle
        practice = restored.practice
        coaching = Coaching(restoring: restored)
        profile = restored.profile
        match = restored.match
        draft = PlacementModel(
          human: restored.match?.human ?? seatCycle.next.human, haptics: haptics,
          habits: restored.habits)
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
      persist(wait: true)
    case .reset: resetProgress()
    case .computer: failure = nil
    case nil: return
    }
    restartDriver()
  }

  @discardableResult
  func place(_ move: Move, using method: PlacementMethod = .tap) -> Bool {
    guard humanTurn, let match, apply(match.perspective.canonical(move), using: method) else {
      return false
    }
    #if DEBUG
      NeuralTrace.record("human placed seat=\(match.human)")
    #endif
    restartDriver()
    return true
  }

  func resign() {
    guard page == .game, var current = match, !current.isOver, !current.awaitingSettlement else {
      return
    }
    stopDriver()
    stopAnalysis()
    menuPresented = false
    draft.cancel()
    if current.ratingEvidence?.hasTimeouts == true {
      current.requestResignation()
      match = current
      persist()
      restartDriver()
      return
    }
    current.settle(resigning: true) { $0.record(in: &profile) }
    match = current
    page = .result
    persist()
  }

  func hurry() {
    guard thinking != nil, !hurrying, !humanOut else { return }
    hurrying = true
    haptics.play(.hurry)
    draft.habits.tempo.hurry()
    persist()
    #if DEBUG
      releaseCapture()
    #endif
    presentationDelay?.cancel()
  }

  func skipToResult() {
    guard page == .game, humanOut else { return }
    skipping = true
    haptics.cancelPending()
    haptics.play(.hurry)
    #if DEBUG
      releaseCapture()
    #endif
    presentationDelay?.cancel()
    if driver == nil { restartDriver() }
  }

  func waitForTurns() async { await driver?.value }

  private func persist(wait: Bool = false) {
    #if DEBUG
      let interval = TurnSignposts.begin("Save")
      defer { interval?.end() }
    #endif
    guard failure != .load, failure != .reset else { return }
    let snapshot = Archive(
      profile: profile, preferences: preferences, match: savedMatch, coaching: coaching,
      seatCycle: seatCycle, habits: draft.habits, practice: practice?.saving(playingPractice))
    if page == .game && active && !wait && failure == nil {
      let id = UUID()
      latestSave = id
      store.enqueue(snapshot) { [weak self] in
        guard let self, self.latestSave == id, self.failure == nil else { return }
        self.saveFailed()
      }
      return
    }
    latestSave = nil
    do { try store.save(snapshot) } catch { saveFailed() }
  }

  private func saveFailed() {
    stopDriver()
    stopAnalysis()
    panel = nil
    failure = .save
  }

  private func apply(_ move: Move, using method: PlacementMethod? = nil) -> Bool {
    #if DEBUG
      let interval = TurnSignposts.begin("Apply")
      defer { interval?.end() }
    #endif
    guard var current = match else { return false }
    let previous = current.board
    let lessonCompleted = method.map { lesson != nil || teaches($0) } ?? false
    do { try current.play(move) } catch { return false }
    if let method {
      draft.habits.tempo.record(turnClock.finish())
      draft.learnPlacement(current.perspective.screen(move), using: method)
      coaching.placed(remaining: current.humanState.inventory.piecesLeft, using: method)
      draft.cancel()
    } else {
      draft.reconcile(from: previous, to: current.board)
    }
    match = current
    if !skipping, let ply = current.history.last {
      landing = Landing(
        game: current.id, ply: ply,
        retired: Player.allCases.filter { !previous[$0].isOut && current.board[$0].isOut },
        lessonCompleted: lessonCompleted)
    }
    persist()
    turnClock.running(humanTurn)
    return true
  }

  func displayLanding(_ ply: Ply) {
    #if DEBUG
      let interval = TurnSignposts.begin("Feedback")
      defer { interval?.end() }
    #endif
    guard let landing, landing.ply == ply else { return }
    self.landing = nil
    guard let current = match, current.id == landing.game, current.history.last == ply,
      page == .game, active, !menuPresented, !skipping, failure == nil
    else { return }
    let human = ply.player == current.human
    let retired = !landing.retired.isEmpty
    if human {
      haptics.play(.place, cells: ply.move.piece.size)
      if landing.lessonCompleted && !retired && !current.position.isFinished {
        haptics.schedule(.lesson, after: Rhythm.lesson)
      }
    } else {
      haptics.play(ply.player == current.table.rivalSeat ? .rival : .computer)
    }
    if retired {
      #if DEBUG
        MotionTrace.current?.mark(
          "retired", .dissolve,
          detail: String(describing: landing.retired))
      #endif
      haptics.schedule(.pass, after: human ? Rhythm.lesson : Rhythm.handover)
    }
    if current.isHumanTurn && !human {
      haptics.schedule(.yourTurn, after: retired ? 300 : Rhythm.handover)
    }
  }

  private func stopAnalysis() {
    analysisWorker?.cancel()
    analysisWorker = nil
  }

  private func analyzePendingMoves() {
    guard analysisWorker == nil, let current = match, !current.isOver, !current.awaitingSettlement,
      current.ratingEvidence?.pending.isEmpty == false
    else { return }
    let id = current.id
    analysisWorker = Task(priority: .utility) { [weak self, analyser] in
      while !Task.isCancelled, let decision = self?.match?.ratingEvidence?.pending.first {
        let result: Result<MoveAnalysis, DecisionFailure>
        do {
          result = try await decision.evaluate(using: analyser)
        } catch {
          return
        }
        guard !Task.isCancelled, let self, self.page == .game, self.active,
          self.match?.id == id, self.match?.finish == nil
        else { return }
        self.savedMatch?.resolveDecision(decision.index, result: result)
        self.persist()
        if self.failure != nil { break }
      }
      if !Task.isCancelled { self?.analysisWorker = nil }
    }
  }

  private func stopDriver() {
    turnClock.running(false)
    driver?.cancel()
    #if DEBUG
      releaseCapture()
    #endif
    presentationDelay?.cancel()
    presentationDelay = nil
    driver = nil
    thinkingSnapshot = nil
    chosenReply = nil
    hurrying = false
  }

  private func restartDriver() {
    stopDriver()
    guard page == .game, active, !menuPresented, failure == nil else { return }
    turnClock.running(humanTurn)
    defer { analyzePendingMoves() }
    guard !humanTurn else { return }
    driver = Task { [weak self] in
      do {
        try await self?.advance()
      } catch is CancellationError {
      } catch {
        if !Task.isCancelled {
          self?.thinkingSnapshot = nil
          self?.chosenReply = nil
          self?.failure = .computer
        }
      }
    }
  }

  private func reply(to current: Match, level: Level) async throws -> Move? {
    if let decide { return try await decide(current.position, level, current.moveSeed) }
    return try await ComputerEngine.choose(
      in: current.position, level: level, seed: current.moveSeed
    ) { [weak self] snapshot in
      guard !Task.isCancelled, let self, self.match?.id == current.id,
        self.match?.moveSeed == current.moveSeed, self.thinking != nil
      else { return }
      #if DEBUG
        let interval = TurnSignposts.begin("Candidates")
        defer { interval?.end() }
      #endif
      let projected = snapshot.viewed(from: current.perspective)
      self.thinkingSnapshot = projected
      #if DEBUG
        MotionTrace.current?.mark(
          "searchReport", .magnet,
          detail: "\(current.moveSeed) \(level.rawValue) \(projected.progress) "
            + projected.candidates.map { "\($0.move.origin.row),\($0.move.origin.column)" }.joined(
              separator: " ")
        )
        NeuralTrace.record(
          "snapshot seed=\(current.moveSeed) level=\(level.rawValue) progress=\(snapshot.progress) candidates=\(snapshot.candidates.count)"
        )
      #endif
    }
  }

  private func advance() async throws {
    var exitNotice: ContinuousClock.Instant?
    while let current = match, page == .game, active, !menuPresented, failure == nil {
      try Task.checkCancellation()
      if !current.position.isFinished, current.humanExit != nil, exitNotice == nil {
        exitNotice = .now
      }
      if current.awaitingSettlement {
        stopAnalysis()
        async let recovered = current.ratingEvidence?.settling(
          using: analyser, includePending: !current.resignationRequested)
        if !current.resignationRequested {
          let elapsed = exitNotice.map { ContinuousClock.now - $0 } ?? .seconds(2)
          try await wait(max(Rhythm.review, .seconds(2) - elapsed))
        }
        let evidence = try await recovered
        try Task.checkCancellation()
        guard var latest = match, latest.id == current.id, latest.awaitingSettlement else {
          return
        }
        latest.completeSettlement(evidence) { $0.record(in: &profile) }
        match = latest
        page = .result
        persist()
        return
      }
      guard let turn = current.position.turn, let level = current.table[turn] else { return }
      let start = ContinuousClock.now
      #if DEBUG
        MotionTrace.current?.mark(
          "search", .breathe, detail: "\(current.moveSeed) \(level.rawValue) \(turn)")
      #endif
      func pace() -> TurnPace {
        TurnPace(
          speed: preferences.speed, rival: turn == current.table.rivalSeat,
          hurrying: hurrying, playingOut: humanOut,
          opening: current.history.isEmpty && entrance?.lightsCorners == true,
          tempo: draft.habits.tempo)
      }
      #if DEBUG
        if let trace = MotionTrace.current {
          let duration = pace().interval.components
          let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
          trace.mark("tempo", detail: "\(preferences.speed.rawValue) \(seconds) seconds")
        }
      #endif
      guard let move = try await reply(to: current, level: level) else { throw InvalidReply() }
      try Task.checkCancellation()
      #if DEBUG
        try await pauseForCapture(current.moveSeed)
      #endif
      let reading = pace()
      try await wait(reading.readingTime(after: .now - start))
      if pace() != reading {
        try await wait(pace().readingTime(after: .now - start))
      }
      chosenReply = current.perspective.screen(move)
      #if DEBUG
        MotionTrace.current?.mark("resolve", .magnet, detail: "\(current.moveSeed) \(move.piece)")
      #endif
      try await wait(pace().decisionTime(after: .now - start))
      #if DEBUG
        let commit = ContinuousClock.now
        let interval = pace().interval
      #endif
      thinkingSnapshot = nil
      chosenReply = nil
      guard apply(move) else { throw InvalidReply() }
      if humanTurn || humanOut { hurrying = false }
      #if DEBUG
        MotionTrace.current?.mark(
          "landed", .settle,
          detail: "\(current.moveSeed) \(level.rawValue) \(NeuralTrace.milliseconds(since: start))")
        NeuralTrace.record(
          "played seed=\(current.moveSeed) seat=\(turn) level=\(level.rawValue)"
            + " minimum=\(paced && !skipping ? interval : .zero)"
            + " elapsed=\(NeuralTrace.milliseconds(since: start))"
            + " commit=\(NeuralTrace.milliseconds(since: commit))"
        )
      #endif
    }
  }

  private func wait(_ duration: Duration) async throws {
    try Task.checkCancellation()
    guard paced && !skipping && duration > .zero else { return }
    let delay = Task<Void, Never> { try? await Task.sleep(for: duration) }
    presentationDelay = delay
    await withTaskCancellationHandler {
      await delay.value
    } onCancel: {
      delay.cancel()
    }
    try Task.checkCancellation()
    presentationDelay = nil
  }

  private struct InvalidReply: Error {}
}

extension GameModel {
  var canPractice: Bool { practiceAccess.availability == .available }
  var hasPausedPractice: Bool { canPractice && practice?.paused != nil }

  var rematchTable: ComputerTable {
    if let levels = match?.practiceLevels, let practice {
      return levels.table(for: practiceHuman(practice.seats.next.human))
    }
    return nextTable
  }

  func openPractice(from frame: CGRect? = nil) {
    guard canPractice, page == .home, active, failure == nil, panel == nil,
      practiceSetup == nil
    else { return }
    if let paused = practice?.paused {
      enterPractice(paused, resuming: true, from: frame)
      return
    }
    let progress = practice ?? PracticeProgress()
    practice = progress
    haptics.play(.panel)
    practiceSetup = PracticeSetup(
      human: practiceHuman(progress.seats.next.human), levels: progress.levels)
  }

  func startPractice(_ setup: PracticeSetup, from frame: CGRect? = nil) {
    guard canPractice, page == .home, active, failure == nil, practiceSetup === setup,
      let practice, practice.paused == nil, setup.human == practiceHuman(practice.seats.next.human)
    else { return }
    practiceSetup = nil
    dealPractice(setup.levels, from: frame)
  }

  private func practiceHuman(_ dealt: Player) -> Player {
    #if DEBUG
      forcedHuman ?? dealt
    #else
      dealt
    #endif
  }

  private func dealPractice(_ levels: PracticeLevels, from frame: CGRect?) {
    guard canPractice, var progress = practice else { return }
    let human = practiceHuman(progress.deal(levels))
    practice = progress
    let seed: UInt64
    #if DEBUG
      seed = practiceSeed ?? UInt64.random(in: .min ... .max)
      practiceSeed = nil
    #else
      seed = UInt64.random(in: .min ... .max)
    #endif
    enterPractice(Match(practice: levels, human: human, seed: seed), resuming: false, from: frame)
  }

  private func enterPractice(_ game: Match, resuming: Bool, from frame: CGRect?) {
    if page == .result {
      entrance = BoardEntry(source: .again, origin: .zero)
    } else {
      entrance = frame.map { BoardEntry(source: resuming ? .resume : .play, origin: $0) }
      haptics.play(.play)
    }
    nextGame = nil
    clearing = false
    turnClock = TurnClock()
    draft = PlacementModel(human: game.human, haptics: haptics, habits: draft.habits)
    match = game
    skipping = false
    persist()
    page = .game
    restartDriver()
  }
}
