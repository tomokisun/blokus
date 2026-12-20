import Foundation
import KadoRules

private struct Branch {
  let prior: Double
  let orientation: Orientation
  let row: UInt8
  let column: UInt8
  var child: Int32 = -1

  init(_ move: Move, prior: Double) {
    self.prior = prior
    orientation = move.orientation
    row = UInt8(move.origin.row)
    column = UInt8(move.origin.column)
  }

  var move: Move {
    Move(orientation: orientation, origin: Cell(row: Int(row), column: Int(column)))
  }
}

private struct VisitNode {
  let board: Position
  let forecast: SIMD4<Double>
  var total: SIMD4<Double>
  var count = 1
  var branches: [Branch]
  var expanded = [Int]()
  var next: Int?

  init(_ board: Position, terminal scores: Scores) {
    self.board = board
    forecast = SpatialPolicy.result(scores)
    total = forecast
    branches = []
  }

  init(_ board: Position, legal: [Placement], output: [Float]) throws {
    guard let mover = board.turn, output.count == SpatialOutput.width, !legal.isEmpty else {
      throw MoveAnalysis.AnalysisError.invalidEvaluation
    }
    self.board = board
    let utility = SpatialPolicy.utilities(output, player: mover)
    forecast = utility
    total = utility
    var weights = legal.map { Double(output[SpatialPolicy.action($0, player: mover)]) }
    let peak = weights.max()!
    var mass = 0.0
    for i in weights.indices {
      weights[i] = exp(weights[i] - peak)
      mass += weights[i]
    }
    guard mass.isFinite, (0..<4).allSatisfy({ utility[$0].isFinite }) else {
      throw MoveAnalysis.AnalysisError.invalidEvaluation
    }
    branches = legal.indices.map { Branch(legal[$0].move, prior: weights[$0] / mass) }
  }

  mutating func bestUnvisited() -> Int {
    if let next { return next }
    var best = -1
    for i in branches.indices where branches[i].child < 0 {
      if best < 0 || branches[i].prior > branches[best].prior { best = i }
    }
    next = best
    return best
  }

  mutating func connect(_ action: Int, to index: Int) {
    branches[action].child = Int32(index)
    expanded.append(action)
    if next == action { next = nil }
  }
}

private struct VisitPath {
  let nodes: [Int]
  let index: Int?
  let board: Position
}

#if DEBUG
  private final class TreeLifetime {
    private let report = Opponent.traceNeural

    init() { report?(.treeCreated) }
    deinit { report?(.treeReleased) }
  }
#endif

private struct VisitTree {
  #if DEBUG
    private let lifetime = TreeLifetime()
  #endif
  var nodes: [VisitNode]
  let player: Int
  let rootMoves: [Placement]
  let logits: [Double]
  let noise: [Double]
  let initial: [Int]
  var order: [Int]

  init(
    board: Position, player: Player, legal: [Placement], output: [Float], seed: UInt64, budget: Int
  ) throws {
    let root = try VisitNode(board, legal: legal, output: output)
    self.player = player.rawValue
    nodes = [root]
    nodes.reserveCapacity(budget + 1)
    rootMoves = legal
    var random = RandomStream(seed: seed)
    let scores = legal.map { Double(output[SpatialPolicy.action($0, player: player)]) }
    let draws = legal.map { _ in 0.11 * random.gumbel() }
    logits = scores
    noise = draws
    let sorted = legal.indices.sorted { scores[$0] + draws[$0] > scores[$1] + draws[$1] }
    order = Array(sorted.prefix(min(16, max(2, budget / 2))))
    initial = order.sorted()
  }

  var leader: Move { rootMoves[order[0]].move }

  func drawOpening(seed: UInt64) -> Move {
    let children = initial.compactMap { index -> OpeningChoice.Child? in
      let id = nodes[0].branches[index].child
      guard id >= 0 else { return nil }
      let child = nodes[Int(id)]
      return OpeningChoice.Child(
        index: index, visits: child.count, q: child.total[player] / Double(child.count))
    }
    let choice = OpeningChoice.pick(children, winner: order[0], seed: seed)
    return rootMoves[choice].move
  }

  mutating func select(_ index: Int) -> Int {
    var best = nodes[index].bestUnvisited()
    let node = nodes[index]
    let seat = node.board.turn!.rawValue
    let count = Double(node.count)
    let scale = 1.6 * count.squareRoot()
    let first = node.total[seat] / count - 0.04
    var maximum = best < 0 ? -Double.infinity : first + scale * node.branches[best].prior
    for i in node.expanded {
      let branch = node.branches[i]
      let child = nodes[Int(branch.child)]
      let n = Double(child.count)
      let score = child.total[seat] / n + scale * branch.prior / (1 + n)
      if score > maximum || (score == maximum && i < best) {
        best = i
        maximum = score
      }
    }
    return best
  }

  mutating func descend(_ action: Int) throws -> VisitPath {
    var path = [0]
    var index = 0
    var edge = action
    while true {
      let branch = nodes[index].branches[edge]
      if branch.child < 0 {
        var board = nodes[index].board
        try board.play(branch.move)
        return VisitPath(nodes: path, index: edge, board: board)
      }
      index = Int(branch.child)
      path.append(index)
      if nodes[index].branches.isEmpty {
        return VisitPath(nodes: path, index: nil, board: nodes[index].board)
      }
      edge = select(index)
    }
  }

  mutating func backup(_ path: VisitPath, child: VisitNode?) {
    let parent = path.nodes.last!
    let value: SIMD4<Double>
    if let child, let index = path.index {
      nodes[parent].connect(index, to: nodes.count)
      nodes.append(child)
      value = child.forecast
    } else {
      value = nodes[parent].forecast
    }
    for index in path.nodes {
      nodes[index].total += value
      nodes[index].count += 1
    }
  }

  mutating func rank(_ reports: ThinkingReports?, work: Int) {
    let root = nodes[0]
    var mass = 0.0
    var total = 0.0
    var maximum = 0
    for index in initial {
      let branch = root.branches[index]
      if branch.child < 0 { continue }
      let node = nodes[Int(branch.child)]
      maximum = max(maximum, node.count)
      mass += branch.prior
      total += branch.prior * node.total[player] / Double(node.count)
    }
    let n = Double(root.count - 1)
    let mixed =
      mass > 0 ? (root.forecast[player] + n * total / mass) / (1 + n) : root.forecast[player]
    let scale = 1.5 * (50 + Double(maximum))
    func score(_ i: Int) -> Double {
      let index = Int(root.branches[i].child)
      let q = index < 0 ? mixed : nodes[index].total[player] / Double(nodes[index].count)
      return logits[i] + scale * (q - mixed) + noise[i]
    }
    order = order.sorted { score($0) > score($1) }
    if let reports {
      let choices = order.prefix(3).map { Choice(placement: rootMoves[$0], priority: score($0)) }
      reports.rank(choices, work: work)
    }
  }
}

struct DeepPlacementSearch: Sendable {
  enum Profile: Equatable, Sendable {
    case standard
    case extended(opening: OpeningChoice)

    static let extendedVisits = 4_096

    var visits: Int {
      switch self {
      case .standard: 512
      case .extended: Self.extendedVisits
      }
    }

    func network(from evaluator: any PositionEvaluator) -> (any SpatialEvaluator)? {
      switch self {
      case .standard: evaluator.spatialEvaluator
      case .extended: evaluator.splitSpatialEvaluator
      }
    }
  }

  private let profile: Profile
  private let network: any SpatialEvaluator

  init(network: any SpatialEvaluator, profile: Profile = .extended(opening: .leader)) {
    self.profile = profile
    self.network = network
  }

  private func expand(_ paths: [VisitPath], before deadline: ContinuousClock.Instant) async throws
    -> [VisitNode?]
  {
    var children = [VisitNode?](repeating: nil, count: paths.count)
    var inputs = [PositionFeatures]()
    var indices = [Int]()
    for i in paths.indices where paths[i].index != nil {
      try Task.checkCancellation()
      let board = paths[i].board
      if let scores = board.finalScores {
        children[i] = VisitNode(board, terminal: scores)
      } else if let player = board.turn {
        inputs.append(PositionFeatures(board, perspective: BoardPerspective(player)))
        indices.append(i)
      }
    }
    if inputs.isEmpty { return children }
    let results = try await network.predict(inputs, before: deadline)
    #if DEBUG
      Opponent.traceNeural?(.positionsEvaluated(results.count))
    #endif
    guard results.count == indices.count else { throw MoveAnalysis.AnalysisError.invalidEvaluation }
    for (index, output) in zip(indices, results) {
      let board = paths[index].board
      children[index] = try VisitNode(board, legal: board.placements(), output: output)
    }
    return children
  }

  @concurrent
  func select(in position: Position, seed: UInt64) async throws
    -> (move: Move?, work: Int, capped: Bool)
  {
    try await select(in: position, seed: seed, reports: nil)
  }

  @concurrent
  func select(
    in board: Position, seed: UInt64, reports: ThinkingReports?,
    cap: Duration = .milliseconds(9_850)
  ) async throws -> (move: Move?, work: Int, capped: Bool) {
    try Task.checkCancellation()
    let deadline = ContinuousClock.now + cap
    guard let player = board.turn else { return (nil, 0, false) }
    let legal = board.placements()
    guard legal.count > 1 else { return (legal.first?.move, 0, false) }
    let budget = profile.visits
    reports?.budget(budget + 1)
    var tree: VisitTree
    do {
      guard ContinuousClock.now < deadline else { throw SearchLimit.Expired() }
      let input = PositionFeatures(board, perspective: BoardPerspective(player))
      let predictions = try await network.predict([input], before: deadline)
      #if DEBUG
        Opponent.traceNeural?(.positionsEvaluated(predictions.count))
      #endif
      guard predictions.count == 1 else { throw MoveAnalysis.AnalysisError.invalidEvaluation }
      tree = try VisitTree(
        board: board, player: player, legal: legal, output: predictions[0], seed: seed,
        budget: budget)
    } catch is SearchLimit.Expired {
      try Task.checkCancellation()
      return (legal[0].move, 0, true)
    }
    if let reports {
      let choices = tree.order.prefix(3).map {
        Choice(placement: legal[$0], priority: tree.logits[$0] + tree.noise[$0])
      }
      reports.rank(choices, work: 1)
    }
    var consumed = 0
    var rounds = 0
    while consumed < budget {
      try Task.checkCancellation()
      if ContinuousClock.now >= deadline { return (tree.leader, consumed, true) }
      if rounds == 0 {
        if consumed > 0 && tree.order.count > 1 {
          tree.order.removeLast(tree.order.count / 2)
        }
        let phases = max(1, Int(ceil(log2(Double(tree.order.count)))))
        rounds = max(1, (budget - consumed) / (phases * tree.order.count))
      }
      rounds -= 1
      let choices = tree.order.prefix(budget - consumed)
      let paths = try choices.map { try tree.descend($0) }
      do {
        let children = try await expand(paths, before: deadline)
        for (path, child) in zip(paths, children) { tree.backup(path, child: child) }
      } catch is SearchLimit.Expired {
        try Task.checkCancellation()
        return (tree.leader, consumed, true)
      }
      consumed += paths.count
      tree.rank(reports, work: paths.count)
    }
    try Task.checkCancellation()
    if case .extended(let opening) = profile, consumed == budget, .now < deadline,
      opening.samples(board)
    {
      let sampled = tree.drawOpening(seed: seed)
      try Task.checkCancellation()
      if .now < deadline { return (sampled, consumed, false) }
    }
    return (tree.leader, consumed, .now >= deadline)
  }
}
