import KadoMatchmaking
import KadoRules
import Observation

enum DetailDestination: Identifiable, Hashable {
  case player(Player)
  case move(Int)
  case moves
  case squares

  var id: Self { self }
  var section: DetailSection {
    switch self {
    case .player: .players
    case .moves, .move: .moves
    case .squares: .squares
    }
  }

  var selectedMoveID: Int? {
    if case .move(let id) = self { return id }
    return nil
  }

  var selectedPlayer: Player? {
    if case .player(let player) = self { return player }
    return nil
  }

  var players: [Player] {
    guard let selectedPlayer else { return Player.allCases }
    return [selectedPlayer] + Player.allCases.filter { $0 != selectedPlayer }
  }
}

enum DetailSection: String, CaseIterable, Identifiable {
  case players, moves, squares
  var id: String { rawValue }
  var name: String {
    switch self {
    case .players: Words.players
    case .moves: Words.turns
    case .squares: Words.squares
    }
  }
}

extension Cell {
  var spoken: String { Words.rowColumn(row + 1, column + 1) }

  var neighbors: [Cell] {
    (-1...1).flatMap { dy in
      (-1...1).compactMap { dx in
        let next = Cell(row: row + dy, column: column + dx)
        return next != self && next.isOnBoard ? next : nil
      }
    }
  }
}

extension Orientation {
  var arrangement: String {
    ([Words.size(width, height)] + cells.map(\.spoken)).joined(separator: Words.listSeparator)
  }
}

extension Ply {
  var spoken: String {
    ([Words.moveNumber(id + 1), Words.label(player), Words.label(move.piece)]
      + move.cells.map(\.spoken)).joined(separator: Words.listSeparator)
  }
}

extension ComputerTable {
  var rivalLegend: String {
    uniqueLeader ? Words.rivalHelp : Words.sharedRivalHelp
  }
}

extension Match {
  var latestSoloMove: Ply? {
    guard isHumanTurn,
      Player.allCases.allSatisfy({ $0 == human || position[$0].isOut })
    else { return nil }
    return history.last { $0.player == human }
  }

  var replies: [Ply] {
    history.reversed().lazy.filter { $0.player != human }.prefix(3).reversed()
  }

  func connections(to move: Move) -> [Cell] {
    let occupied = humanState.cells
    var result: [Cell] = []
    for cell in move.cells {
      for neighbor in cell.neighbors
      where neighbor.row != cell.row && neighbor.column != cell.column
        && occupied.contains(neighbor) && !result.contains(neighbor)
      {
        result.append(neighbor)
      }
    }
    return result
  }

  func describe(_ move: Move, candidate: PlacementModel.Candidate?, reminder: RuleViolation? = nil)
    -> String
  {
    var parts = [Words.label(move.piece)]
    if let candidate {
      parts.append(Words.candidateNumber(candidate.number, candidate.count))
      if candidate.turned { parts.append(Words.turnedForFit) }
    }
    if let violation = board.violation(for: move, as: human) {
      parts.append(violation == reminder ? Words.reason(violation) : Words.invalid)
    } else {
      parts.append(Words.valid)
    }
    parts += move.cells.map(\.spoken)
    let links = connections(to: move)
    if !links.isEmpty { parts += [Words.connects] + links.map(\.spoken) }
    if candidate == nil { parts.append(Words.choices(options[move.piece].count)) }
    return parts.joined(separator: Words.listSeparator)
  }
}

@MainActor @Observable
final class BoardExplorer {
  let match: Match
  let selectedMove: Ply?
  let replies: [Ply]
  let otherMoves: [Ply]
  private let occupants: [Cell: Ply]
  var section: DetailSection
  var row: Int
  var column: Int

  init(match: Match, preview: Move?, section: DetailSection, selectedMoveID: Int? = nil) {
    self.match = match
    self.section = section
    let selected = match.history.first { $0.id == selectedMoveID }
    selectedMove = selected
    replies = match.replies.filter { $0.id != selected?.id }
    let recent = Set(replies.map(\.id))
    otherMoves = match.history.reversed().filter {
      !recent.contains($0.id) && $0.id != selected?.id
    }
    let origin = match.perspective.screen(match.human.start)
    let last = match.humanState.cells.isEmpty ? nil : match.history.last?.move.cells.first
    let first = selected?.move.cells.first ?? preview?.cells.first ?? last ?? origin
    row = first.row + 1
    column = first.column + 1
    occupants = Dictionary(
      uniqueKeysWithValues: match.history.flatMap { ply in
        ply.move.cells.map { ($0, ply) }
      })
  }

  var focus: Cell { Cell(row: row - 1, column: column - 1) }

  func inspect(_ cell: Cell) {
    guard cell.isOnBoard else { return }
    row = cell.row + 1
    column = cell.column + 1
    section = .squares
  }

  func ply(at cell: Cell) -> Ply? { occupants[cell] }

  func describe(_ cell: Cell) -> String {
    if let ply = occupants[cell] {
      return [Words.label(ply.player), Words.label(ply.move.piece), Words.moveNumber(ply.id + 1)]
        .joined(separator: Words.listSeparator)
    }
    return match.humanState.openCorners.contains(cell) ? Words.openCorner : Words.empty
  }
}
