public enum RuleViolation: Error, Equatable, Sendable {
  case gameOver
  case outOfBounds
  case pieceAlreadyUsed
  case overlap
  case mustCoverStart
  case sharesEdge
  case missingCorner
}

public struct Position: Equatable, Sendable {
  public private(set) var turn: Player? = .blue
  public private(set) var occupied = CellSet()
  private var players = Seats(
    blue: PlayerState(.blue), yellow: PlayerState(.yellow),
    red: PlayerState(.red), green: PlayerState(.green)
  )

  public init() {}

  public func viewed(from perspective: BoardPerspective) -> Self {
    guard perspective.viewer != .blue else { return self }
    var board = self
    board.occupied = CellSet()
    for player in Player.allCases {
      let state = players[player].viewed(from: perspective)
      board.players[player] = state
      board.occupied = board.occupied | state.cells
    }
    return board
  }

  public subscript(player: Player) -> PlayerState { players[player] }
  public var isFinished: Bool { turn == nil }

  public var finalScores: Scores? {
    guard isFinished else { return nil }
    return Scores(
      blue: players.blue.score, yellow: players.yellow.score,
      red: players.red.score, green: players.green.score
    )
  }

  public func isLegal(_ move: Move) -> Bool {
    (try? validated(move, for: turn)) != nil
  }

  public func canPlace(_ move: Move, for player: Player) -> Bool {
    (try? validated(move, for: player)) != nil
  }

  public func violation(for move: Move, as player: Player? = nil) -> RuleViolation? {
    do {
      _ = try validated(move, for: player ?? turn)
      return nil
    } catch { return error }
  }

  private func validated(_ move: Move, for seat: Player?) throws(RuleViolation) -> Placement {
    guard let seat, !players[seat].isOut else { throw .gameOver }
    guard move.isOnBoard else { throw .outOfBounds }
    let player = players[seat]
    guard player.inventory.contains(move.piece) else { throw .pieceAlreadyUsed }
    let placement = Placement(move)
    guard !occupied.intersects(placement.cells) else { throw .overlap }
    guard !player.edges.intersects(placement.cells) else { throw .sharesEdge }
    guard player.openCorners.intersects(placement.cells) else {
      throw player.cells.isEmpty ? .mustCoverStart : .missingCorner
    }
    return placement
  }

  public func legalMoves() -> [Move] {
    guard let turn else { return [] }
    return legalMoves(for: turn)
  }

  public func legalMoves(for player: Player) -> [Move] {
    var result: [Move] = []
    players[player].visitPlacements(occupied: occupied) {
      result.append($0.move)
      return false
    }
    return result
  }

  package func placementCounts(for player: Player) -> InlineArray<21, Int> {
    var counts = InlineArray<21, Int>(repeating: 0)
    players[player].visitPlacements(occupied: occupied) { placement in
      counts[Int(placement.orientation.piece.rawValue)] += 1
      return false
    }
    return counts
  }

  public func playablePieces(for player: Player) -> Set<Piece> {
    var playable: UInt32 = 0
    let state = players[player]
    state.visitPlacements(occupied: occupied) {
      playable |= $0.pieceBit
      return playable == state.inventory.bits
    }
    return Set(Piece.allCases.filter { playable & $0.bit != 0 })
  }

  package func placements() -> [Placement] {
    guard let turn else { return [] }
    var result: [Placement] = []
    result.reserveCapacity(players[turn].inventory.piecesLeft * 8)
    players[turn].visitPlacements(occupied: occupied) {
      result.append($0)
      return false
    }
    return result
  }

  public mutating func play(_ move: Move) throws(RuleViolation) {
    let placement = try validated(move, for: turn)
    playGenerated(placement)
  }

  package mutating func playGenerated(_ placement: Placement) {
    let mover = turn!
    occupied = occupied | placement.cells
    players[mover].place(placement, occupied: occupied)
    var next = mover.next
    while next != mover {
      players[next].coverCorners(with: placement.cells)
      next = next.next
    }
    advance(after: mover)
  }

  private mutating func advance(after mover: Player) {
    var next = mover
    repeat {
      next = next.next
      if !players[next].isOut {
        if players[next].canMove(occupied: occupied) {
          turn = next
          return
        }
        players[next].hasPassed = true
      }
    } while next != mover
    turn = nil
  }
}
