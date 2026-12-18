import KadoRules

struct SeatStatus {
  enum Activity { case moving, thinking, waiting, blocked, complete }
  let player: Player
  let inventory: Inventory
  let activity: Activity

  init(_ player: Player, in match: Match) {
    let state = match.position[player]
    self.player = player
    inventory = state.inventory
    if inventory.piecesLeft == 0 {
      activity = .complete
    } else if state.hasPassed {
      activity = .blocked
    } else if !match.isOver, match.position.turn == player {
      activity = player == .blue ? .moving : .thinking
    } else {
      activity = .waiting
    }
  }

  var active: Bool { activity == .moving || activity == .thinking }

  private static let total = Double(Piece.allCases.reduce(0) { $0 + $1.size })
  var progress: Double { 1 - Double(inventory.squaresLeft) / Self.total }

  var action: String? {
    switch activity {
    case .moving: Words.yourTurn
    case .thinking: Words.thinking
    case .blocked: Words.out
    case .complete: Words.usedAll
    case .waiting: nil
    }
  }

  var value: String {
    [action, Words.squaresLeft(inventory.squaresLeft), Words.piecesLeft(inventory.piecesLeft)]
      .compactMap { $0 }.joined(separator: ", ")
  }
}
