import Foundation
import KadoAI
import KadoRules

enum Differential {
  private struct Case: Decodable {
    let index: Int
    let record: GameRecord
    let scores: Scores?
  }

  static func write(from source: URL, to destination: URL) throws {
    let records = try Data(contentsOf: source, options: .mappedIfSafe)
    let decoder = JSONDecoder()
    try Data("KADXPOS1".utf8).write(to: destination, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: destination)
    defer { try? file.close() }
    try file.seekToEnd()
    var games = 0
    var positions = 0
    for line in records.split(separator: 10) {
      try Task.checkCancellation()
      let game = try decoder.decode(Case.self, from: line)
      guard game.index == games else { throw ExportError.invalidRecord }
      var data = Data()
      data.reserveCapacity(512 * 1024)
      var board = Position()
      for move in game.record.moves {
        append(board, selected: move, to: &data)
        try board.play(move)
      }
      guard let final = board.finalScores, game.scores == nil || game.scores == final else {
        throw ExportError.invalidRecord
      }
      append(board, selected: nil, to: &data)
      try file.write(contentsOf: data)
      games += 1
      positions += game.record.moves.count + 1
    }
    guard games > 0 else { throw ExportError.invalidRecord }
    print("games", games, "positions including terminal", positions)
  }

  private static func code(_ move: Move) -> UInt32 {
    let origin = UInt32(move.origin.row * Cell.boardSize + move.origin.column)
    let orientation = UInt32(move.piece.orientations.firstIndex(of: move.orientation)!)
    return origin | (orientation << 9) | (UInt32(move.piece.rawValue) << 12)
  }

  private static func append(_ board: Position, selected: Move?, to data: inout Data) {
    data.append(UInt8(board.turn?.rawValue ?? 4))
    var passes: UInt8 = 0
    for player in Player.allCases where board[player].hasPassed {
      passes |= 1 << player.rawValue
    }
    data.append(passes)
    for player in Player.allCases {
      data.append(UInt8(bitPattern: Int8(board[player].score)))
    }
    withUnsafeBytes(of: (selected.map(code) ?? UInt32.max).littleEndian) {
      data.append(contentsOf: $0)
    }
    for player in Player.allCases {
      let codes = board.legalMoves(for: player).map { code($0).littleEndian }
      withUnsafeBytes(of: UInt16(codes.count).littleEndian) { data.append(contentsOf: $0) }
      codes.withUnsafeBytes { data.append(contentsOf: $0) }
    }
    let features = PositionFeatures(board, perspective: BoardPerspective(board.turn ?? .blue))
    features.cells.withUnsafeBytes { data.append(contentsOf: $0) }
    features.context.withUnsafeBytes { data.append(contentsOf: $0) }
  }
}
