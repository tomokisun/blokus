import KadoRules

enum Lesson: String, CaseIterable, Codable, Sendable {
  case start, corner, edge
}

enum PlacementMethod: String, CaseIterable, Codable, Sendable {
  case tap, drag, locator
}

struct Coaching: Codable, Sendable {
  private var lessons: Set<Lesson> = []
  private var methods: Set<PlacementMethod> = []

  init() {}

  init(restoring archive: Archive) {
    if let saved = archive.coaching {
      self = saved
    } else if archive.profile.measuringProgress > 0 {
      lessons = Set(Lesson.allCases)
    } else if let match = archive.match {
      lessons = Set(Lesson.allCases.prefix(match.history.count { $0.player == match.human }))
    }
  }

  func lesson(for remaining: Int) -> Lesson? {
    let placed = Piece.allCases.count - remaining
    guard Lesson.allCases.indices.contains(placed) else { return nil }
    let rule = Lesson.allCases[placed]
    return lessons.contains(rule) ? nil : rule
  }

  func teaches(_ method: PlacementMethod) -> Bool {
    !methods.contains(method)
  }

  mutating func placed(remaining: Int, using method: PlacementMethod) {
    if let rule = lesson(for: remaining + 1) { lessons.insert(rule) }
    methods.insert(method)
  }
}
