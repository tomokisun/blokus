import Foundation
import KadoAI
import KadoRules

struct Dataset {
  private let file: FileHandle
  private var decisions = 0
  private var covered = 0
  private var byLevel = [Int: Int]()

  static func write(from source: URL, to destination: URL) throws {
    let start = ContinuousClock.now
    let games = try Data(contentsOf: source, options: .mappedIfSafe)
    let decoder = JSONDecoder()
    try Data("KADOPV01".utf8).write(to: destination, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: destination)
    defer { try? file.close() }
    try file.seekToEnd()
    var dataset = Dataset(file: file)
    var count = 0
    for line in games.split(separator: 10) {
      let game = try decoder.decode(TrainingGame.self, from: line)
      guard game.index == count else { throw ExportError.invalidRecord }
      try dataset.encode(game)
      count += 1
      if count.isMultiple(of: 512) {
        try FileHandle.standardError.write(contentsOf: Data("encoded \(count) games\n".utf8))
      }
    }
    guard count > 0 else { throw ExportError.invalidRecord }
    print("games", count, "positions", dataset.decisions, "policy labels", dataset.covered)
    print("levels", dataset.byLevel.sorted { $0.key < $1.key }, "elapsed", start.duration(to: .now))
  }

  private mutating func encode(_ game: TrainingGame) throws {
    var position = Position()
    var data = Data()
    data.reserveCapacity(384_000)
    for (ply, move) in game.record.moves.enumerated() {
      try Task.checkCancellation()
      guard let player = position.turn else { throw ExportError.invalidRecord }
      let perspective = BoardPerspective(player)
      let board = PositionFeatures(position, perspective: perspective)
      let policy = PolicyEncoding(position, for: player)
      let candidates = PolicyCandidate.ranked(
        in: position, for: player, limit: PolicyEncoding.candidates)
      guard let best = candidates.first else { throw ExportError.invalidRecord }
      let target = candidates.firstIndex { $0.placement.move == move }
      let level = game.levels[player]
      guard Level(rawValue: level) != nil || level == 101 || level == 102 else {
        throw ExportError.invalidRecord
      }
      var gameID = UInt32(game.index).littleEndian
      withUnsafeBytes(of: &gameID) { data.append(contentsOf: $0) }
      data.append(contentsOf: [
        UInt8(ply), UInt8(level), UInt8(target ?? 255), UInt8(candidates.count),
      ])
      for index in 0..<4 {
        data.append(UInt8(bitPattern: Int8(game.scores[perspective.seat(index)])))
      }
      board.cells.withUnsafeBytes { data.append(contentsOf: $0) }
      board.context.withUnsafeBytes { data.append(contentsOf: $0) }

      var indices = [UInt16](
        repeating: PolicyEncoding.padding,
        count: PolicyEncoding.candidates * PolicyEncoding.maxIndices)
      var priors = [Float](repeating: -1_000, count: PolicyEncoding.candidates)
      for (index, candidate) in candidates.enumerated() {
        let keys = policy.indices(for: candidate.placement)
        guard keys.count <= PolicyEncoding.maxIndices else { throw ExportError.invalidRecord }
        let start = index * PolicyEncoding.maxIndices
        indices.replaceSubrange(start..<(start + keys.count), with: keys)
        priors[index] = candidate.prior - best.prior
      }
      indices.withUnsafeBytes { data.append(contentsOf: $0) }
      priors.withUnsafeBytes { data.append(contentsOf: $0) }
      try position.play(move)
      decisions += 1
      byLevel[level, default: 0] += 1
      if target != nil { covered += 1 }
    }
    guard position.finalScores == game.scores else { throw ExportError.invalidRecord }
    try file.write(contentsOf: data)
  }
}
