import Foundation
import KadoAI
import KadoNeural
import KadoRules
import Synchronization

final class TreeTape: PositionEvaluator {
  private let base: any PositionEvaluator
  private let storage = Mutex(Data())

  init(_ base: any PositionEvaluator) {
    self.base = base
  }

  var batchSize: Int { base.batchSize }

  func evaluate(_ inputs: [PositionFeatures]) async throws -> [PositionEstimate] {
    let outputs = try await base.evaluate(inputs)
    guard inputs.count == outputs.count else { throw ExportError.invalidRecord }
    storage.withLock { data in
      for (features, estimate) in zip(inputs, outputs) {
        features.cells.withUnsafeBytes { data.append(contentsOf: $0) }
        features.context.withUnsafeBytes { data.append(contentsOf: $0) }
        estimate.components.prefix(PolicyEncoding.size + 4).withUnsafeBytes {
          data.append(contentsOf: $0)
        }
      }
    }
    return outputs
  }

  private static func code(_ move: Move) -> UInt32 {
    let cell = move.origin.row * Cell.boardSize + move.origin.column
    let index = move.piece.orientations.firstIndex(of: move.orientation)!
    return UInt32(cell) | (UInt32(index) << 9) | (UInt32(move.piece.rawValue) << 12)
  }

  static func run(_ args: [String]) async throws {
    guard args.count == 2 else { throw ExportError.invalidArguments }
    let corpus = try Data(contentsOf: URL(fileURLWithPath: args[0]), options: .mappedIfSafe)
    let url = URL(fileURLWithPath: args[1])
    try Data("KADXNET1".utf8).write(to: url, options: .withoutOverwriting)
    let output = try FileHandle(forWritingTo: url)
    defer { try? output.close() }
    try output.seekToEnd()
    let network = try await KadoNetwork.prewarm(cpuOnly: true)
    var random = RandomStream(seed: 38106)
    for line in corpus.split(separator: 10) {
      let record = try JSONDecoder().decode(TrainingGame.self, from: line)
      var board = Position()
      for (ply, move) in record.record.moves.enumerated() {
        let compact = (record.index + ply).isMultiple(of: 2)
        let tier: DeepLevel = compact ? .compactTree : .guidedTree
        guard let model = network.evaluator(for: compact ? .original : .refined)
        else { throw ExportError.missingDecision }
        let tape = TreeTape(model)
        let seed = random.next()
        guard let answer = try await tier.chooseMove(in: board, seed: seed, evaluator: tape)
        else { throw ExportError.missingDecision }
        let payload = tape.storage.withLock { $0 }
        var data = Data([compact ? 27 : 28])
        withUnsafeBytes(of: seed.littleEndian) { data.append(contentsOf: $0) }
        for word in [code(move), code(answer), UInt32(payload.count)] {
          withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) }
        }
        try output.write(contentsOf: data)
        try output.write(contentsOf: payload)
        try board.play(move)
      }
      guard board.finalScores == record.scores else { throw ExportError.invalidRecord }
    }
  }
}
