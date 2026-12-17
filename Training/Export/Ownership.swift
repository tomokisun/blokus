import Foundation
import KadoAI
import KadoRules

enum Ownership {
  static func write(from source: URL, to destination: URL) throws {
    let games = try Data(contentsOf: source, options: .mappedIfSafe)
    let decoder = JSONDecoder()
    try Data("KADOEND1".utf8).write(to: destination, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: destination)
    defer { try? file.close() }
    try file.seekToEnd()
    for (index, line) in games.split(separator: 10).enumerated() {
      try Task.checkCancellation()
      let game = try decoder.decode(TrainingGame.self, from: line)
      guard game.index == index else { throw ExportError.invalidRecord }
      let final = try game.record.replay()
      guard final.finalScores == game.scores else { throw ExportError.invalidRecord }
      let maps = Player.allCases.map { player in
        let perspective = BoardPerspective(player)
        var labels = [UInt8](repeating: 4, count: PositionFeatures.area)
        for index in 0..<4 {
          for cell in final[perspective.seat(index)].cells {
            labels[perspective.index(of: cell)] = UInt8(index)
          }
        }
        return Data(labels)
      }
      var position = Position()
      var targets = Data()
      for move in game.record.moves {
        guard let player = position.turn else { throw ExportError.invalidRecord }
        targets.append(maps[player.rawValue])
        try position.play(move)
      }
      try file.write(contentsOf: targets)
    }
  }
}
