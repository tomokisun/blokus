#if DEBUG
  import KadoAI
  import KadoRules
  import SwiftUI
  import QuartzCore

  @MainActor
  @Observable
  final class TurnProbe: NSObject {
    static let shared = TurnProbe()
    var label = "warming"
    var samples = [String]()
    var ready = false
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var gaps = [Double]()

    @ObservationIgnored private var begun = 0.0
    @ObservationIgnored private var worstAt = 0.0
    @ObservationIgnored private var activeMax = 0.0

    func menu() {
      NeuralTrace.record(
        "menu opened at \(label) elapsed=\(Int((CACurrentMediaTime() - begun) * 1000))")
    }

    @objc private func frame() {
      let time = CACurrentMediaTime()
      let gap = 1000 * (time - last)
      if gap > gaps.max() ?? 0 { worstAt = 1000 * (time - begun) }
      if last - begun > 0.4 { activeMax = max(activeMax, gap) }
      gaps.append(gap)
      last = time
    }

    func run(
      _ opponent: Opponent, in position: Position, seed: UInt64, counter: NeuralTrace.Counter
    ) async throws -> Move? {
      let start = ContinuousClock.now
      gaps = []
      last = CACurrentMediaTime()
      begun = last
      activeMax = 0
      worstAt = 0
      let display = CADisplayLink(target: self, selector: #selector(frame))
      display.add(to: .main, forMode: .common)
      link = display
      defer {
        display.invalidate()
        link = nil
      }
      var count = 0
      var progress = 0.0
      var previous: ContinuousClock.Instant?
      var shortest = Double.infinity
      label = "running"
      for try await event in ComputerEngine.thinking(
        in: position, level: opponent.level, seed: seed)
      {
        switch event {
        case .snapshot(let state):
          precondition(state.candidates.allSatisfy { position.isLegal($0.move) })
          precondition(state.progress >= progress && state.progress <= 1)
          if let previous { shortest = min(shortest, NeuralTrace.milliseconds(since: previous)) }
          previous = .now
          progress = state.progress
          count += 1
          label =
            "live L\(opponent.level.rawValue) \(Int(100 * progress))% ×\(state.candidates.count)"
        case .decision(let move):
          frame()
          let elapsed = NeuralTrace.milliseconds(since: start)
          let readings = gaps.sorted()
          let p95 = readings[(readings.count * 95 - 1) / 100]
          let calls = counter.counts
          let line =
            "level=\(opponent.level.rawValue) snapshots=\(count) min_interval=\(Int(min(9999, shortest))) ms=\(Int(elapsed)) frames=\(readings.count) p95=\(Int(p95)) max=\(Int(readings.last!)) at=\(Int(worstAt)) later_max=\(Int(activeMax)) inputs=\(calls.evaluated) fallback=\(calls.fallback)"
          samples.append(line)
          NeuralTrace.record(line)
          label = "done"
          return move
        }
      }
      throw CancellationError()
    }
  }

  struct ProbeHUD: View {
    let probe = TurnProbe.shared

    var body: some View {
      Text(probe.label)
        .font(.caption.monospacedDigit())
        .padding(2)
        .background(.regularMaterial)
        .allowsHitTesting(false)
        .accessibilityIdentifier(id)
        .accessibilityValue(probe.samples.joined(separator: " / "))
    }

    private var id: String {
      if probe.samples.count == 3 { return "probe.complete" }
      if probe.label.hasPrefix("live") { return "probe.live" }
      return probe.ready ? "probe.ready" : "probe.warming"
    }
  }
#endif
