#if DEBUG
  import Foundation
  import KadoRules
  import KadoMatchmaking

  struct RecordedGame: Decodable {
    let seed: UInt64
    let record: GameRecord

    static func library() throws -> [Self] {
      guard let url = Bundle.main.url(forResource: "Scenarios", withExtension: "json") else {
        throw CocoaError(.fileNoSuchFile)
      }
      return try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
    }
  }

  enum Scenario: String {
    case opening, midgame, resume, precise, thinking
    case second = "second-turn"
    case initialResult = "first-result"
    case finalBoard = "final-board"
    case damaged = "damaged-save"
    case out = "out-of-moves"
    case preview = "dragging-preview"
    case win = "result-win"
    case progress = "home-progress"
    case instructions, settings, privacy

    var checkpoint: Int {
      switch self {
      case .preview: 28
      case .thinking: 33
      default: 32
      }
    }

    func state() throws -> Archive {
      var data = Archive()
      if self == .opening { return data }
      let games = try RecordedGame.library()
      if self == .initialResult || self == .second {
        guard let first = games.first else { throw CocoaError(.fileReadCorruptFile) }
        var match = Match(table: data.profile.nextTable, seed: first.seed)
        let moves = first.record.moves
        for move in moves.prefix(self == .second ? 4 : moves.count) { try match.play(move) }
        match.settle(profile: &data.profile)
        data.match = match
        return data
      }
      for sample in games.dropLast() {
        if self == .out {
          var match = Match(table: data.profile.nextTable, seed: sample.seed)
          for move in sample.record.moves {
            try match.play(move)
            if match.position[.blue].hasPassed && !match.position.isFinished {
              data.match = match
              return data
            }
          }
        }
        guard let scores = try sample.record.replay().finalScores else {
          throw CocoaError(.fileReadCorruptFile)
        }
        data.profile.finish(scores, against: data.profile.nextTable)
      }
      if [.midgame, .preview, .precise, .resume, .thinking, .win, .finalBoard].contains(self) {
        guard let showcase = games.last else { throw CocoaError(.fileReadCorruptFile) }
        var match = Match(table: data.profile.nextTable, seed: showcase.seed)
        let moves = showcase.record.moves
        for move in moves.prefix(self == .win || self == .finalBoard ? moves.count : checkpoint) {
          try match.play(move)
        }
        match.settle(profile: &data.profile)
        data.match = match
      }
      return data
    }
  }

  extension Scenario {
    fileprivate static func damagedSample() throws -> ArchiveStore {
      var archive = try Scenario.resume.state()
      archive.preferences = Preferences(speed: .fast, haptics: false, hints: false)
      let directory = URL.temporaryDirectory.appending(path: "RecoverySample")
      let file = directory.appending(path: "session.json")
      let store = ArchiveStore(file: file)
      try store.save(archive)
      let bytes = try Data(contentsOf: file)
      guard var data = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
        var game = data["match"] as? [String: Any]
      else { throw CocoaError(.fileReadCorruptFile) }
      game.removeValue(forKey: "record")
      data["match"] = game
      try JSONSerialization.data(withJSONObject: data).write(to: file, options: .atomic)
      return store
    }
  }

  extension GameModel {
    static func launch(arguments: [String]) -> GameModel {
      func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        return arguments.dropFirst(index + 1).first
      }
      let scenario = value(after: "-scenario").flatMap(Scenario.init(rawValue:))
      let name = value(after: "-human-color") ?? value(after: "-human-colour")
      let override = Player.allCases.first { String(describing: $0) == name?.lowercased() }
      if scenario == .damaged, let damaged = try? Scenario.damagedSample() {
        return GameModel(store: damaged)
      }
      let store: ArchiveStore = scenario == nil ? .live : .temporary
      if arguments.contains("-reset-state") {
        try? store.removeBackups()
        try? store.save(Archive())
      }
      let data = try? scenario?.state()
      let model = GameModel(
        store: store, archive: data,
        seed: value(after: "-seed").flatMap(UInt64.init),
        skipLessons: arguments.contains("-skip-coach"))
      model.forcedHuman = override
      if arguments.contains("-long-think-table") {
        model.tableOverride = .longThinkTable
      } else if arguments.contains("-mixed-long-table") {
        model.tableOverride = .mixedLongTable
      } else if arguments.contains("-neural-table") {
        model.tableOverride = .neuralTable
      }
      if arguments.contains("-fast") { model.preferences.speed = .fast }
      switch scenario {
      case .opening, .second, .midgame, .preview, .precise: model.play()
      case .finalBoard: model.inspectFinalBoard()
      case .out, .thinking:
        model.capturePly = data?.match?.moveSeed
        model.play()
      case .settings: model.panel = .settings
      case .instructions: model.panel = .instructions
      case .privacy: model.panel = .privacy
      default: break
      }
      if scenario == .preview || scenario == .precise, let sample = try? RecordedGame.library().last
      {
        model.previewLifted = scenario == .preview
        model.previewMove = sample.record.moves.dropFirst(model.match?.history.count ?? 0).first
      }
      return model
    }
  }
#endif
