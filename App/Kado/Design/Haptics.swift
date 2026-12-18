import CoreHaptics
import Foundation

#if DEBUG
  import QuartzCore
#endif

extension HapticScore {
  func pattern(for mode: HapticMode) throws -> CHHapticPattern {
    var curves: [CHHapticParameterCurve] = []
    let events = pulses.map { pulse in
      let parameters: [CHHapticEventParameter] = [
        .init(parameterID: .hapticIntensity, value: pulse.intensity * mode.gain),
        .init(parameterID: .hapticSharpness, value: pulse.sharpness),
      ]
      let start = Double(pulse.offset) / 1000
      guard pulse.duration > 0 else {
        return CHHapticEvent(
          eventType: .hapticTransient, parameters: parameters, relativeTime: start)
      }
      let duration = Double(pulse.duration) / 1000
      curves.append(
        CHHapticParameterCurve(
          parameterID: .hapticIntensityControl,
          controlPoints: [
            .init(relativeTime: 0, value: 0.03),
            .init(relativeTime: Double(pulse.attack) / 1000, value: 1),
            .init(relativeTime: duration, value: 0.01),
            .init(relativeTime: duration + 0.003, value: 1),
          ], relativeTime: start))
      return CHHapticEvent(
        eventType: .hapticContinuous, parameters: parameters,
        relativeTime: start, duration: duration)
    }
    return try CHHapticPattern(events: events, parameterCurves: curves)
  }
}

@MainActor
protocol HapticOutput: AnyObject {
  func prepare(mode: HapticMode, inGame: Bool)
  func play(_ score: HapticScore, replacing: Bool)
  func stop()
}

@MainActor
final class DeviceHaptics: HapticOutput {
  private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
  private var engine: CHHapticEngine?
  private var players = [HapticScore: any CHHapticPatternPlayer]()
  private var sounding: (any CHHapticPatternPlayer)?
  private var mode = HapticMode.off
  private var inGame = false
  private var generation = 0
  private var ready = false
  private var starting = false

  func prepare(mode: HapticMode, inGame: Bool) {
    guard supported else { return }
    guard mode != .off else {
      stop()
      return
    }
    let changed = self.mode != mode
    self.mode = mode
    self.inGame = inGame
    if engine == nil { connect() }
    engine?.isAutoShutdownEnabled = !inGame
    if ready, changed { buildPlayers() }
    startIfNeeded()
  }

  private func connect() {
    guard let next = try? CHHapticEngine() else { return }
    generation += 1
    let identifier = generation
    next.playsHapticsOnly = true
    next.stoppedHandler = { @Sendable [weak self] reason in
      Task { @MainActor in
        guard let self, self.generation == identifier else { return }
        self.ready = false
        self.starting = false
        self.sounding = nil
        if self.inGame && reason == .idleTimeout { self.startIfNeeded() }
      }
    }
    next.resetHandler = { @Sendable [weak self] in
      Task { @MainActor in
        guard let self, self.generation == identifier else { return }
        self.stopPlayers()
        self.ready = false
        self.starting = false
        self.startIfNeeded()
      }
    }
    engine = next
  }

  private func startIfNeeded() {
    guard let engine, !ready, !starting, mode != .off else { return }
    starting = true
    let identifier = generation
    engine.start { @Sendable [weak self] error in
      let started = error == nil
      Task { @MainActor in
        guard let self, self.generation == identifier else { return }
        self.starting = false
        self.ready = started
        if started { self.buildPlayers() }
      }
    }
  }

  private func buildPlayers() {
    stopPlayers()
    guard let engine else { return }
    for score in HapticScore.all {
      players[score] = try? engine.makePlayer(with: score.pattern(for: mode))
    }
  }

  func play(_ score: HapticScore, replacing: Bool) {
    guard ready, let engine, !engine.isMutedForHaptics else {
      startIfNeeded()
      return
    }
    if replacing { try? sounding?.stop(atTime: CHHapticTimeImmediate) }
    guard let player = players[score] else { return }
    do {
      try player.start(atTime: CHHapticTimeImmediate)
      sounding = player
    } catch {
      ready = false
      startIfNeeded()
    }
  }

  private func stopPlayers() {
    try? sounding?.stop(atTime: CHHapticTimeImmediate)
    sounding = nil
    players.removeAll()
  }

  func stop() {
    generation += 1
    mode = .off
    starting = false
    ready = false
    stopPlayers()
    engine?.stop(completionHandler: nil)
    engine = nil
  }
}

@MainActor
final class Haptics {
  private let output: any HapticOutput
  #if DEBUG
    var trace = MotionTrace.current
  #endif
  private let origin = ContinuousClock.now
  private var mixer = HapticMixer()
  private var mode = HapticMode.off
  private var active = false
  private var queued = [HapticCue: Task<Void, Never>]()

  init(output: any HapticOutput = DeviceHaptics()) {
    self.output = output
  }

  func configure(_ mode: HapticMode, active: Bool, inGame: Bool) {
    if self.mode != mode || self.active != active {
      cancelPending()
      mixer = HapticMixer()
    }
    self.mode = mode
    self.active = active
    if active && mode != .off {
      output.prepare(mode: mode, inGame: inGame)
    } else {
      output.stop()
    }
  }

  func cancelPending() {
    for task in queued.values { task.cancel() }
    queued.removeAll()
  }

  func schedule(_ cue: HapticCue, after milliseconds: Int) {
    guard active else { return }
    queued[cue]?.cancel()
    queued[cue] = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch { return }
      self?.queued[cue] = nil
      self?.play(cue)
    }
  }

  @discardableResult
  func play(_ event: HapticCue, cells: Int = 1) -> HapticMixer.Output {
    #if DEBUG
      let start = CACurrentMediaTime()
    #endif
    let score = HapticScore(event, cells: cells)
    let elapsed = origin.duration(to: .now).components
    let ms = Int(elapsed.seconds) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000)
    let choice = mixer.request(score, at: ms, mode: active ? mode : .off)
    if choice == .start || choice == .replace {
      output.play(score, replacing: choice == .replace)
    }
    #if DEBUG
      trace?.haptic(score, mode: mode, decision: choice, start: start)
    #endif
    return choice
  }
}
