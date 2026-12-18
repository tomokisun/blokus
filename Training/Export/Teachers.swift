import KadoAI
import KadoRules

enum Teachers: Sendable {
  case search
  case neural
  case trees(InferenceSession)

  var workerLimit: Int {
    if case .search = self { return 12 }
    return 4
  }

  func lineup(index: Int) -> Seats<Int> {
    let groups: [[Int]]
    switch self {
    case .search:
      groups = [
        [24, 23, 22, 23], [23, 21, 24, 22], [24, 23, 24, 21], [22, 23, 23, 21],
        [23, 24, 22, 24], [23, 23, 22, 23], [24, 21, 23, 21], [24, 24, 23, 23],
      ]
    case .neural:
      groups = [
        [26, 25, 26, 25], [25, 26, 24, 26], [26, 25, 23, 24], [26, 26, 26, 26],
        [25, 26, 26, 24], [26, 22, 25, 26], [24, 24, 26, 26], [26, 25, 26, 26],
      ]
    case .trees:
      groups = [
        [102, 26, 101, 26], [102, 26, 102, 25], [102, 26, 25, 24], [102, 102, 26, 101],
        [26, 102, 26, 102], [26, 25, 101, 102], [102, 25, 26, 26], [102, 102, 101, 26],
      ]
    }
    let group = groups[(index / 4) % groups.count]
    func teacher(_ seat: Int) -> Int { group[(seat + index) % 4] }
    return Seats(blue: teacher(0), yellow: teacher(1), red: teacher(2), green: teacher(3))
  }

  func move(for teacher: Int, in position: Position, seed: UInt64) async throws -> Move? {
    if case .trees(let model) = self {
      if teacher == 101 {
        return try await DeepLevel.tree.chooseUsingRegisteredModel(in: position, seed: seed)
      }
      if teacher == 102 {
        return try await DeepLevel.tree.chooseMove(in: position, seed: seed, evaluator: model)
      }
    }
    guard let level = Level(rawValue: teacher) else { throw ExportError.invalidArguments }
    return try await Opponent(level: level).teachingMove(in: position, seed: seed)
  }
}
