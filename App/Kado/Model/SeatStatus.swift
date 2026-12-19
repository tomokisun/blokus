import CoreGraphics
import KadoRules

struct SeatStatus: Equatable {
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
      activity = player == match.human ? .moving : .thinking
    } else {
      activity = .waiting
    }
  }

  var active: Bool { activity == .moving || activity == .thinking }

  static let total = Piece.allCases.reduce(0) { $0 + $1.size }
  var placed: Int { Self.total - inventory.squaresLeft }
  var progress: Double { Double(placed) / Double(Self.total) }

  static func filledWidth(placed: Int, width: CGFloat, scale: CGFloat) -> CGFloat {
    if placed == total { return width }
    let pixels = Int((width * scale).rounded(.down))
    let used = (pixels * placed + total - 1) / total
    return CGFloat(used) / scale
  }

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
      .compactMap { $0 }.joined(separator: Words.listSeparator)
  }
}
