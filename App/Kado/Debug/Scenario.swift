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
      if [.midgame, .preview, .precise, .resume, .thinking, .win].contains(self) {
        guard let showcase = games.last else { throw CocoaError(.fileReadCorruptFile) }
        var match = Match(table: data.profile.nextTable, seed: showcase.seed)
        let moves = showcase.record.moves
        for move in moves.prefix(self == .win ? moves.count : checkpoint) { try match.play(move) }
        match.settle(profile: &data.profile)
        data.match = match
      }
      return data
    }
  }

  extension GameModel {
    static func launch(arguments: [String]) -> GameModel {
      func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        return arguments.dropFirst(index + 1).first
      }
      let scenario = value(after: "-scenario").flatMap(Scenario.init(rawValue:))
      let store: ArchiveStore = scenario == nil ? .live : .temporary
      if arguments.contains("-reset-state") { try? store.save(Archive()) }
      let data = try? scenario?.state()
      let model = GameModel(
        store: store, archive: data,
        seed: value(after: "-seed").flatMap(UInt64.init),
        skipLessons: arguments.contains("-skip-coach"))
      if arguments.contains("-fast") { model.preferences.speed = .fast }
      switch scenario {
      case .opening, .midgame, .preview, .precise: model.play()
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
