import Foundation
import KadoRules

private struct Edge {
  let placement: Placement
  let probability: Double
  var child: Int?
}

private struct Node {
  let position: Position
  let estimate: SIMD4<Double>
  var policy: PositionEstimate?
  var edges: [Edge] = []
  var total: SIMD4<Double>
  var visits = 1

  init(_ position: Position, prediction: PositionEstimate?) {
    self.position = position
    self.policy = prediction
    var values = SIMD4<Double>.zero
    if let prediction, let mover = position.turn {
      for seat in Player.allCases {
        values[seat.rawValue] = prediction.margin(for: seat, relativeTo: mover)
      }
    } else if let scores = position.finalScores {
      for seat in Player.allCases { values[seat.rawValue] = Double(min(4, scores[seat])) }
    }
    estimate = values - values.sum() / 4
    total = estimate
  }

  mutating func expand(for mover: Player, tier: DeepLevel) {
    guard let policy else { return }
    let priors = PolicyCandidate.ranked(in: position, for: mover, limit: PolicyEncoding.candidates)
    let encoding = PolicyEncoding(position, for: mover)
    let ply = Player.allCases.reduce(84) { $0 - position[$1].inventory.piecesLeft }
    let scale = tier.priorScale(ply: ply)
    let options = priors.map { move in
      let keys = encoding.indices(for: move.placement)
      let adjustment = policy.priorityAdjustment(
        for: keys, level: .reply16, scale: scale, fullPolicy: tier.usesTeacherPrior)
      return Choice(placement: move.placement, priority: Double(move.prior) + adjustment)
    }.sorted { $0.priority > $1.priority }.prefix(10)
    let first = options[0].priority
    let weights = options.map { exp(0.8 * scale * ($0.priority - first)) }
    let sum = weights.reduce(0, +)
    edges = zip(options, weights).map { Edge(placement: $0.placement, probability: $1 / sum) }
    self.policy = nil
  }
}

private struct Tree {
  let move: Choice
  var nodes: [Node]
  var path = [Int]()
  var pending: Int?

  mutating func descend(_ tier: DeepLevel) -> Position {
    path.removeAll(keepingCapacity: true)
    pending = nil
    var index = 0
    while true {
      path.append(index)
      guard let mover = nodes[index].position.turn else { return nodes[index].position }
      nodes[index].expand(for: mover, tier: tier)
      let count = Double(nodes[index].visits)
      let exploration = 4.0 * sqrt(count)
      let unvisited = nodes[index].total[mover.rawValue] / count - 0.25
      var best = -Double.infinity
      var action = 0
      for (i, edge) in nodes[index].edges.enumerated() {
        let value: Double
        if let next = edge.child {
          let n = Double(nodes[next].visits)
          value = nodes[next].total[mover.rawValue] / n + exploration * edge.probability / (1 + n)
        } else {
          value = unvisited + exploration * edge.probability
        }
        if value > best {
          best = value
          action = i
        }
      }
      let selected = nodes[index].edges[action]
      if let next = selected.child {
        index = next
      } else {
        pending = action
        var child = nodes[index].position
        child.playGenerated(selected.placement)
        return child
      }
    }
  }

  mutating func backUp(_ leaf: Node) {
    if let pending {
      nodes[path.last!].edges[pending].child = nodes.count
      nodes.append(leaf)
    }
    for index in path {
      nodes[index].visits += 1
      nodes[index].total += leaf.estimate
    }
  }

  func choice(for mover: Player, weight: Double) -> Choice {
    let root = nodes[0]
    let current = root.total[mover.rawValue] / Double(root.visits)
    let estimate = root.estimate[mover.rawValue] * 0.2 + current * 0.8
    return Choice(placement: move.placement, priority: move.priority + weight * estimate)
  }
}

struct PolicyTree {
  private let search: NeuralSearch
  private let tier: DeepLevel
  private let stages: [(width: Int, visits: Int)]

  init(search: NeuralSearch, width: Int, tier: DeepLevel) {
    self.search = search
    self.tier = tier
    switch tier {
    case .guidedTree, .doubledTree:
      let visits = 10 * tier.multiplier
      stages = [(width, visits), (min(width, 8), 2 * visits), (min(width, 4), 4 * visits)]
    case .compactTree:
      stages = [(width, 6), (min(width, 8), 10), (min(width, 4), 18)]
    case .deepTree:
      stages = [(width, 8), (min(width, 12), 16), (min(width, 8), 24), (min(width, 4), 48)]
    case .tree:
      stages = [(width, 8), (min(width, 8), 16), (min(width, 4), 32)]
    }
  }

  var work: Int { stages[0].width + stages.reduce(0) { $0 + $1.width * $1.visits } }

  func select(from choices: [Choice], best: inout Move) async throws -> [Choice] {
    let roots = choices.map { choice in
      var position = search.position
      position.playGenerated(choice.placement)
      return position
    }
    let initial = try await evaluate(roots)
    var forest = zip(choices, initial).map { Tree(move: $0, nodes: [$1]) }
    let weight = search.level.valueWeight(remaining: search.remaining)
    var order = Array(choices.indices)
    var leaders = forest.map { $0.choice(for: search.player, weight: weight) }
      .sorted { $0.priority > $1.priority }
    best = leaders[0].placement.move
    search.reports?.rank(leaders)
    for stage in stages {
      order.removeLast(order.count - stage.width)
      for _ in 0..<stage.visits {
        try search.limit.check()
        let leaves = try order.map { index in
          try search.limit.check()
          return forest[index].descend(tier)
        }
        let nodes = try await evaluate(leaves)
        for (index, node) in zip(order, nodes) { forest[index].backUp(node) }
        let ranked = order.map { ($0, forest[$0].choice(for: search.player, weight: weight)) }
          .sorted { $0.1.priority > $1.1.priority }
        order = ranked.map(\.0)
        leaders = ranked.map(\.1)
        best = leaders[0].placement.move
        search.reports?.rank(leaders)
      }
    }
    return leaders
  }

  private func evaluate(_ positions: [Position]) async throws -> [Node] {
    var results = [Node]()
    let size = search.evaluator.batchSize
    for start in stride(from: 0, to: positions.count, by: size) {
      try search.limit.check()
      let batch = positions[start..<min(positions.count, start + size)]
      let inputs = batch.compactMap { node in
        node.turn.map { PositionFeatures(node, perspective: BoardPerspective($0)) }
      }
      let estimates = inputs.isEmpty ? [] : try await search.infer(inputs)
      var iterator = estimates.makeIterator()
      for position in batch {
        results.append(Node(position, prediction: position.isFinished ? nil : iterator.next()))
      }
      search.reports?.advance(batch.count)
    }
    return results
  }
}
