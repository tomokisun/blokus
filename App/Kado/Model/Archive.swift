import Foundation
import KadoMatchmaking

enum ComputerSpeed: String, Codable, CaseIterable, Sendable {
  case normal, fast

  var interval: Duration {
    self == .normal ? .milliseconds(900) : .milliseconds(150)
  }
}

struct Preferences: Equatable, Codable, Sendable {
  var speed: ComputerSpeed = .normal
  var haptics = true
  var hints = true
}

struct Archive: Codable, Sendable {
  var profile = PlayerProfile()
  var preferences = Preferences()
  var match: Match?
  var coaching: Coaching?
  var seatCycle = SeatCycle()
}

extension Archive {
  private enum CodingKeys: CodingKey { case profile, preferences, match, coaching, seatCycle }

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    profile = try fields.decode(PlayerProfile.self, forKey: .profile)
    preferences = try fields.decode(Preferences.self, forKey: .preferences)
    match = try fields.decodeIfPresent(Match.self, forKey: .match)
    coaching = try? fields.decode(Coaching.self, forKey: .coaching)
    if fields.contains(.seatCycle) {
      seatCycle = try fields.decode(SeatCycle.self, forKey: .seatCycle)
    }
  }
}

struct ArchiveStore: Sendable {
  let file: URL?

  static let live = ArchiveStore(
    file: URL.applicationSupportDirectory.appending(path: "Kado/session.json"))
  static let temporary = ArchiveStore(file: nil)

  func load() throws -> Archive {
    guard let file else { return Archive() }
    do {
      return try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile {
      return Archive()
    }
  }

  func save(_ archive: Archive) throws {
    guard let file else { return }
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(archive)
    try data.write(to: file, options: .atomic)
  }
}
