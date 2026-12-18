import Foundation
import KadoMatchmaking

struct Recovery: Sendable {
  enum Part: CaseIterable { case match, profile, preferences, seatCycle }
  let original: Data
  let readable: Archive
  let damaged: Set<Part>
  let backupID = UUID()

  init(original: Data) {
    self.original = original
    let parts = try? JSONDecoder().decode(Parts.self, from: original)
    let profile = parts?.profile.flatMap { $0.canRecordGame ? $0 : nil }
    readable = Archive(
      profile: profile ?? PlayerProfile(),
      preferences: parts?.preferences ?? Preferences(), match: parts?.match,
      coaching: parts?.coaching, seatCycle: parts?.seatCycle ?? SeatCycle())
    var damage: Set<Part> = []
    if profile == nil { damage.insert(.profile) }
    if parts?.preferences == nil { damage.insert(.preferences) }
    if parts?.seatCycle == nil { damage.insert(.seatCycle) }
    if parts?.brokenGame != false { damage.insert(.match) }
    damaged = damage
  }

  private struct Parts: Decodable {
    let profile: PlayerProfile?
    let preferences: Preferences?
    let match: Match?
    let coaching: Coaching?
    let seatCycle: SeatCycle?
    let brokenGame: Bool

    private enum CodingKeys: CodingKey { case profile, preferences, match, coaching, seatCycle }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      coaching = try? container.decode(Coaching.self, forKey: .coaching)
      seatCycle =
        container.contains(.seatCycle)
        ? try? container.decode(SeatCycle.self, forKey: .seatCycle) : SeatCycle()
      profile = try? container.decode(PlayerProfile.self, forKey: .profile)
      preferences = try? container.decode(Preferences.self, forKey: .preferences)
      do {
        match = try container.decodeIfPresent(Match.self, forKey: .match)
        brokenGame = false
      } catch {
        match = nil
        brokenGame = true
      }
    }
  }
}

extension ArchiveStore {
  enum Reading {
    case ready(Archive)
    case damaged(Recovery)
    case inaccessible
  }

  func inspect(reservingGame: Bool = false) -> Reading {
    guard let file else { return .ready(Archive()) }
    do {
      let raw = try Data(contentsOf: file)
      guard let archive = try? JSONDecoder().decode(Archive.self, from: raw),
        !reservingGame || archive.profile.canRecordGame
      else { return .damaged(Recovery(original: raw)) }
      return .ready(archive)
    } catch CocoaError.fileReadNoSuchFile {
      return .ready(Archive())
    } catch {
      return .inaccessible
    }
  }

  private var backups: URL? {
    file?.deletingLastPathComponent().appending(path: "DamagedSaves", directoryHint: .isDirectory)
  }

  func repair(_ recovery: Recovery) throws {
    guard let file, let backups, try Data(contentsOf: file) == recovery.original else {
      throw CocoaError(.fileWriteFileExists)
    }
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    let copy = backups.appending(path: recovery.backupID.uuidString + ".json")
    try recovery.original.write(to: copy, options: .atomic)
    try save(recovery.readable)
  }

  func removeBackups() throws {
    guard let backups else { return }
    do { try FileManager.default.removeItem(at: backups) } catch CocoaError.fileNoSuchFile {
      return
    }
  }
}
