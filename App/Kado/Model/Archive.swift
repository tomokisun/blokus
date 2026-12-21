import Foundation
import KadoMatchmaking

enum ComputerSpeed: String, Codable, CaseIterable, Sendable {
  case normal, fast

  var interval: Duration {
    self == .normal ? .milliseconds(940) : .milliseconds(280)
  }
}

enum HapticMode: String, CaseIterable, Codable, Sendable {
  case full, subtle, off

  init(from decoder: any Decoder) throws {
    let value = try decoder.singleValueContainer()
    if let wasEnabled = try? value.decode(Bool.self) {
      self = wasEnabled ? .full : .off
    } else if let mode = try Self(rawValue: value.decode(String.self)) {
      self = mode
    } else {
      throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown haptic mode")
    }
  }

  var gain: Float {
    switch self {
    case .full: 1
    case .subtle: 0.52
    case .off: 0
    }
  }
}

struct Preferences: Equatable, Codable, Sendable {
  var speed: ComputerSpeed = .normal
  var haptics: HapticMode = .full
  var hints = true
}

struct Archive: Codable, Sendable {
  var profile = PlayerProfile()
  var preferences = Preferences()
  var match: Match?
  var coaching: Coaching?
  var seatCycle = SeatCycle()
  var habits = PlayerHabits()
  var practice: PracticeProgress?
}

extension Archive {
  private enum CodingKeys: CodingKey {
    case profile, preferences, match, coaching, seatCycle, habits, practice
  }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    profile = try fields.decode(PlayerProfile.self, forKey: .profile)
    preferences = try fields.decode(Preferences.self, forKey: .preferences)
    match = try fields.decodeIfPresent(Match.self, forKey: .match)
    coaching = try? fields.decode(Coaching.self, forKey: .coaching)
    practice = try? fields.decode(PracticeProgress.self, forKey: .practice)
    if fields.contains(.habits) {
      habits = try fields.decode(PlayerHabits.self, forKey: .habits)
    }
    if fields.contains(.seatCycle) {
      seatCycle = try fields.decode(SeatCycle.self, forKey: .seatCycle)
    }
  }
}

struct ArchiveStore: Sendable {
  let file: URL?
  private let writer = DispatchQueue(label: "Kado.Archive", qos: .userInitiated)

  static let live = ArchiveStore(
    file: URL.applicationSupportDirectory.appending(path: "Kado/session.json"))
  static let temporary = ArchiveStore(file: nil)

  func waitForWrites() {
    if file != nil { writer.sync {} }
  }

  func load() throws -> Archive {
    guard let file else { return Archive() }
    waitForWrites()
    do {
      return try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile {
      return Archive()
    }
  }

  func enqueue(_ archive: Archive, onFailure: @escaping @MainActor @Sendable () -> Void) {
    guard let file else { return }
    writer.async {
      do { try write(archive, to: file) } catch { DispatchQueue.main.async { onFailure() } }
    }
  }

  func save(_ archive: Archive) throws {
    guard let file else { return }
    try writer.sync { try write(archive, to: file) }
  }

  private func write(_ archive: Archive, to file: URL) throws {
    #if DEBUG
      let finish = TurnSignposts.startArchiveWrite()
      defer { finish?() }
    #endif
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(archive)
    try data.write(to: file, options: .atomic)
  }
}
