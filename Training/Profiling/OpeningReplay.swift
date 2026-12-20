import Foundation
import KadoAI
import KadoRules

@main
struct OpeningReplay {
  struct Case: Decodable {
    let seed: UInt64
    let prefix: [Int]
    let winner: Int
    let children: [[UInt64]]
  }

  static let faces = Piece.allCases.flatMap(\.orientations)

  static func move(_ code: Int) -> Move {
    let cell = code % 400
    return Move(
      orientation: faces[code / 400], origin: Cell(row: cell / 20, column: cell % 20))
  }

  static func wire(_ move: Move) -> Int {
    let index = move.piece.orientations.firstIndex(of: move.orientation)!
    return Int(move.piece.rawValue) << 12 | index << 9 | (move.origin.row * 20 + move.origin.column)
  }

  static func run(_ sample: Case) throws -> [Int] {
    let board = try GameRecord(moves: sample.prefix.map(move)).replay()
    let legal = board.legalMoves().map(wire)
    let children = sample.children.map {
      OpeningChoice.Child(index: Int($0[0]), visits: Int($0[1]), q: Double(bitPattern: $0[2]))
    }
    let indices = children.compactMap { legal.firstIndex(of: $0.index) }
    precondition(indices.count == children.count && zip(indices, indices.dropFirst()).allSatisfy(<))
    precondition(children.contains { $0.index == sample.winner })
    precondition(children.reduce(0) { $0 + $1.visits } == 4096)
    let ply = sample.prefix.count
    var stream = RandomStream(seed: sample.seed)
    for _ in 0..<ply { _ = stream.next() }
    let seed = stream.next()
    precondition(seed == Level.strongest.decisionSeed(gameSeed: sample.seed, afterPlacements: ply))
    let enabled = OpeningChoice.d1.samples(board)
    let selection = OpeningChoice.pick(children, winner: sample.winner, seed: seed)
    precondition(OpeningChoice.pick(children, winner: sample.winner, seed: seed) == selection)
    return [enabled ? selection : sample.winner, enabled ? 1 : 0]
  }

  static func main() throws {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let samples = try JSONDecoder().decode([Case].self, from: data)
    try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(samples.map(run)))
  }
}
