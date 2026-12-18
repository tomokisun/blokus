#if DEBUG
  import Foundation
  import QuartzCore
  import UIKit

  struct MotionEvent: Encodable, Sendable {
    let time: Double
    let frame: Int
    let event: String
    var motion: String?
    var detail: String?
    var pattern: [HapticPulse]?
    var gain: Float?
    var policy: String?
    var dispatchMS: Double?
    var intervalMS: Double?
    var refreshMS: Double?
  }

  @MainActor
  final class MotionTrace: NSObject {
    static let current =
      ProcessInfo.processInfo.arguments.contains("-motion-trace") ? MotionTrace() : nil
    private let writer: AsyncStream<MotionEvent>.Continuation
    private var display: CADisplayLink?
    private var frame = 0
    private var last: CFTimeInterval?
    private let epoch = Date().timeIntervalSince1970 - CACurrentMediaTime()

    private override init() {
      let log = AsyncStream<MotionEvent>.makeStream()
      writer = log.continuation
      let file = URL.cachesDirectory.appending(
        path: "motion-\(ProcessInfo.processInfo.processIdentifier).jsonl")
      Task.detached(priority: .utility) {
        let encoder = JSONEncoder()
        guard FileManager.default.createFile(atPath: file.path, contents: nil),
          let handle = try? FileHandle(forWritingTo: file)
        else { return }
        defer { try? handle.close() }
        for await entry in log.stream {
          guard var data = try? encoder.encode(entry) else { continue }
          data.append(10)
          try? handle.write(contentsOf: data)
        }
      }
      super.init()
    }

    func attach() {
      guard display == nil else { return }
      let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?
        .screen
      let maxRate = Float(screen?.maximumFramesPerSecond ?? 60)
      let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
      link.preferredFrameRateRange = CAFrameRateRange(
        minimum: min(60, maxRate), maximum: maxRate, preferred: maxRate)
      display = link
      mark("display", detail: String(Int(maxRate)))
      link.add(to: .main, forMode: .common)
    }

    func running(_ active: Bool) {
      last = nil
      display?.isPaused = !active
      mark(active ? "foreground" : "background")
    }

    @objc private func tick(_ link: CADisplayLink) {
      let time = link.timestamp
      frame += 1
      writer.yield(
        MotionEvent(
          time: epoch + time, frame: frame, event: "frame",
          intervalMS: last.map { (time - $0) * 1000 },
          refreshMS: (link.targetTimestamp - time) * 1000))
      last = time
    }

    func mark(_ name: String, _ motion: Motion? = nil, detail: String? = nil) {
      writer.yield(
        MotionEvent(
          time: epoch + CACurrentMediaTime(), frame: frame, event: name,
          motion: motion?.rawValue, detail: detail))
    }

    func haptic(
      _ score: HapticScore, mode: HapticMode, decision: HapticMixer.Output,
      start: CFTimeInterval
    ) {
      writer.yield(
        MotionEvent(
          time: epoch + start, frame: frame, event: score.cue.rawValue,
          motion: score.cue.motion.rawValue, pattern: score.pulses, gain: mode.gain,
          policy: decision.rawValue, dispatchMS: (CACurrentMediaTime() - start) * 1000))
    }
  }
#endif
