import KadoRules
import Synchronization

public struct ThinkingCandidate: Sendable, Equatable {
  public let move: Move
  public let strength: Double
}

public struct ThinkingSnapshot: Sendable, Equatable {
  public let candidates: [ThinkingCandidate]
  public let progress: Double

  public func viewed(from perspective: BoardPerspective) -> Self {
    guard perspective.viewer != .blue else { return self }
    return Self(
      candidates: candidates.map {
        ThinkingCandidate(move: perspective.screen($0.move), strength: $0.strength)
      }, progress: progress)
  }
}

public enum ThinkingEvent: Sendable, Equatable {
  case snapshot(ThinkingSnapshot)
  case decision(Move?)

  public var progress: Double {
    switch self {
    case .snapshot(let report): report.progress
    case .decision: 1
    }
  }
}

struct ThinkingDelivery {
  static let interval = Duration.milliseconds(100)
  private var earliest: ContinuousClock.Instant?

  mutating func accepts(_ event: ThinkingEvent, at now: ContinuousClock.Instant) -> Bool {
    guard case .snapshot = event else { return true }
    if let earliest, now < earliest { return false }
    earliest = now + Self.interval
    return true
  }
}

public struct ThinkingSequence: AsyncSequence, Sendable {
  public typealias Element = ThinkingEvent
  public struct AsyncIterator: AsyncIteratorProtocol {
    fileprivate let source: ThinkingSequence
    fileprivate var events: AsyncThrowingStream<ThinkingEvent, any Error>.Iterator?

    fileprivate var delivery = ThinkingDelivery()

    public mutating func next() async throws -> ThinkingEvent? {
      try await next(isolation: nil)
    }

    public mutating func next(isolation actor: isolated (any Actor)?) async throws -> ThinkingEvent?
    {
      try Task.checkCancellation()
      if events == nil { events = source.start() }
      while let event = try await events?.next(isolation: actor) {
        try Task.checkCancellation()
        if delivery.accepts(event, at: .now) { return event }
      }
      try Task.checkCancellation()
      return nil
    }
  }

  let opponent: Opponent
  let position: Position
  let seed: UInt64

  public func makeAsyncIterator() -> AsyncIterator {
    AsyncIterator(source: self)
  }

  private func start() -> AsyncThrowingStream<Element, any Error>.Iterator {
    let stream = AsyncThrowingStream<Element, any Error>(bufferingPolicy: .bufferingNewest(2)) {
      output in
      let task = Task {
        let reports = ThinkingReports { output.yield($0) }
        do {
          let move = try await opponent.decide(
            in: position, seed: seed, parallelReplies: true, reports: reports)
          try Task.checkCancellation()
          reports.finish(move)
          output.finish()
        } catch {
          output.finish(throwing: error)
        }
      }
      output.onTermination = { @Sendable _ in task.cancel() }
    }
    return stream.makeAsyncIterator()
  }
}

extension Opponent {
  public func thinking(in position: Position, seed: UInt64) -> ThinkingSequence {
    ThinkingSequence(opponent: self, position: position, seed: seed)
  }
}

final class ThinkingReports: Sendable {
  private struct State {
    var leaders: [ThinkingCandidate] = []
    var scores: [(Move, Double)] = []
    var total = 1
    var done = 0
    var progress = 0.0
    var sent = false
    var earliest: ContinuousClock.Instant

    mutating func rank(_ moves: [(Move, Double)]) {
      guard let first = moves.first else { return }
      leaders = moves.prefix(3).map { move, score in
        ThinkingCandidate(move: move, strength: 1 / (1 + max(0, first.1 - score)))
      }
    }

    mutating func snapshot(at now: ContinuousClock.Instant, final: Bool) -> ThinkingSnapshot? {
      guard !leaders.isEmpty, final || done < total,
        now >= earliest || (final && !sent)
      else { return nil }
      earliest = now + ThinkingDelivery.interval
      sent = true
      progress = final ? 1 : max(progress, min(1, Double(done) / Double(total)))
      return ThinkingSnapshot(candidates: leaders, progress: progress)
    }
  }

  private let state: Mutex<State>
  private let send: @Sendable (ThinkingEvent) -> Void

  init(start: ContinuousClock.Instant = .now, send: @escaping @Sendable (ThinkingEvent) -> Void) {
    state = Mutex(State(earliest: start + ThinkingDelivery.interval))
    self.send = send
  }

  func budget(_ total: Int) {
    state.withLock {
      $0.total = max(1, total)
      $0.done = 0
      $0.scores.removeAll(keepingCapacity: true)
    }
  }

  func rank(_ choices: [Choice], work: Int = 0) {
    update(work: work) { state in
      state.rank(choices.prefix(3).map { ($0.placement.move, $0.priority) })
    }
  }

  func scored(_ move: Move, value: Double, work: Int = 1) {
    update(work: work) { state in
      if let index = state.scores.firstIndex(where: { $0.0 == move }) {
        state.scores[index].1 = max(state.scores[index].1, value)
      } else {
        state.scores.append((move, value))
      }
      state.scores.sort { $0.1 > $1.1 }
      if state.scores.count > 3 { state.scores.removeLast() }
      state.rank(state.scores)
    }
  }

  func advance(_ work: Int) {
    update(work: work) { _ in }
  }

  private func update(work: Int, _ change: (inout State) -> Void) {
    let snapshot = state.withLock {
      change(&$0)
      $0.done += work
      return $0.snapshot(at: .now, final: false)
    }
    if let snapshot { send(.snapshot(snapshot)) }
  }

  func finish(_ move: Move?) {
    if let move {
      let final = state.withLock {
        if $0.leaders.first?.move != move {
          $0.leaders = [ThinkingCandidate(move: move, strength: 1)]
        }
        return $0.snapshot(at: .now, final: true)
      }
      if let final { send(.snapshot(final)) }
    }
    send(.decision(move))
  }
}
