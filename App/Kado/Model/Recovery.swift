import Foundation
import KadoMatchmaking

struct Recovery: Sendable {
  enum Part: CaseIterable {
    case match, profile, preferences, seatCycle
    case orientations, hand, lift, tempo, guidance
  }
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
      coaching: parts?.coaching, seatCycle: parts?.seatCycle ?? SeatCycle(),
      habits: parts?.habits ?? PlayerHabits(), practice: parts?.practice)
    var damage: Set<Part> = parts?.unreadable ?? Set(Part.allCases)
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
    let practice: PracticeProgress?
    let seatCycle: SeatCycle?
    let brokenGame: Bool
    var habits = PlayerHabits()
    var unreadable: Set<Part> = []

    private enum CodingKeys: CodingKey {
      case profile, preferences, match, coaching, seatCycle, habits, practice
    }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      practice = try? container.decode(PracticeProgress.self, forKey: .practice)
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
      if container.contains(.habits) {
        let saved = try? container.nestedContainer(
          keyedBy: PlayerHabits.CodingKeys.self, forKey: .habits)
        func read<Value: Decodable>(
          _ key: PlayerHabits.CodingKeys, _ part: Part, into value: inout Value
        ) {
          if let item = try? saved?.decode(Value.self, forKey: key) {
            value = item
          } else {
            unreadable.insert(part)
          }
        }
        read(.orientations, .orientations, into: &habits.orientations)
        read(.hand, .hand, into: &habits.hand)
        read(.lift, .lift, into: &habits.lift)
        read(.tempo, .tempo, into: &habits.tempo)
        read(.guidance, .guidance, into: &habits.guidance)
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
    waitForWrites()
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
    waitForWrites()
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
    waitForWrites()
    do { try FileManager.default.removeItem(at: backups) } catch CocoaError.fileNoSuchFile {
      return
    }
  }
}
