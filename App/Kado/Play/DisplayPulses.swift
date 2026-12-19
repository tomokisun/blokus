import UIKit

@MainActor
final class DisplayPulses: NSObject {
  private let ticks = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
  private var link: CADisplayLink?
  private var previousTarget: CFTimeInterval?

  static var maximumRate: Float {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let screen =
      scenes.first { $0.activationState == .foregroundActive }?.screen ?? scenes.first?.screen
    return Float(screen?.maximumFramesPerSecond ?? 60)
  }

  static var range: CAFrameRateRange {
    let rate = maximumRate
    return CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
  }

  static func nextFrame() async {
    guard !Task.isCancelled else { return }
    let display = DisplayPulses()
    defer { display.stop() }
    var frames = display.start().makeAsyncIterator()
    _ = await frames.next()
  }

  func start() -> AsyncStream<Double> {
    let display = CADisplayLink(target: self, selector: #selector(sample(_:)))
    link = display
    display.preferredFrameRateRange = Self.range
    display.add(to: .main, forMode: .common)
    return ticks.stream
  }

  func stop() {
    link?.invalidate()
    link = nil
    ticks.continuation.finish()
  }

  @objc private func sample(_ link: CADisplayLink) {
    let target = link.targetTimestamp
    let elapsed = target - (previousTarget ?? link.timestamp)
    previousTarget = target
    if elapsed > 0 { ticks.continuation.yield(elapsed) }
  }
}
