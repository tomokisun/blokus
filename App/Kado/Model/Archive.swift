import Foundation
import KadoMatchmaking

enum ComputerSpeed: String, Codable, CaseIterable, Sendable {
  case normal, fast

  var interval: Duration {
    self == .normal ? .milliseconds(450) : .milliseconds(150)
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
