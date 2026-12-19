#if DEBUG
  import Foundation
  import os

  @MainActor
  enum TurnSignposts {
    nonisolated private static let enabled = ProcessInfo.processInfo.arguments.contains(
      "-turn-signposts")
    nonisolated private static let poster = OSSignposter(subsystem: "Kado", category: "Turn")

    @MainActor struct Interval {
      let name: StaticString
      let state: OSSignpostIntervalState

      func end() {
        poster.endInterval(name, state)
        MotionTrace.current?.mark("end", detail: name.description)
      }
    }

    static func begin(_ name: StaticString) -> Interval? {
      guard enabled else { return nil }
      MotionTrace.current?.mark("begin", detail: name.description)
      return Interval(name: name, state: poster.beginInterval(name, id: poster.makeSignpostID()))
    }

    nonisolated static func startArchiveWrite() -> (() -> Void)? {
      guard enabled else { return nil }
      let state = poster.beginInterval("Atomic write", id: poster.makeSignpostID())
      return { poster.endInterval("Atomic write", state) }
    }

    static func watchMainLoop() {
      guard enabled else { return }
      var work: Interval?
      let phases =
        CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
      let observer = CFRunLoopObserverCreateWithHandler(nil, phases, true, Int.max) { _, phase in
        MainActor.assumeIsolated {
          if phase == .afterWaiting {
            work = begin("Run loop")
          } else {
            work?.end()
            work = nil
          }
        }
      }
      CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
  }
#endif
