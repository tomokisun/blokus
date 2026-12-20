import Foundation

public enum PlacementValidator {
  public static func canPlace(
    pieceId: String,
    variantId: Int,
    origin: BoardPoint,
    playerId: PlayerID,
    state: GameState
  ) -> Bool {
    guard let piece = PieceLibrary.pieceById[pieceId], piece.edition == state.edition else { return false }
    let available = state.remainingPieces[playerId, default: []]
    guard available.contains(pieceId) else { return false }
    let variants = piece.variants
    guard variantId >= 0, variantId < variants.count else { return false }

    let geometry = state.geometry
    let raw = state.board.rawCells
    guard raw.count == geometry.cellCount, geometry.isValidOrigin(origin) else { return false }

    var cellIndices: [Int] = []
    cellIndices.reserveCapacity(variants[variantId].count)
    for variantCell in variants[variantId] {
      let point = BoardPoint(x: variantCell.x + origin.x, y: variantCell.y + origin.y)
      guard geometry.contains(point) else { return false }
      let index = geometry.index(of: point)
      guard raw[index] == 0 else { return false }
      cellIndices.append(index)
    }

    let playerTag = playerId.compactIndex
    let touchesOwnSide = cellIndices.contains { index in
      geometry.edgeNeighbors(of: index).contains { raw[$0] == playerTag }
    }
    if touchesOwnSide { return false }

    if !raw.contains(playerTag) {
      let startIndices = state.startingPoints(for: playerId).map(geometry.index(of:))
      return cellIndices.contains(where: startIndices.contains)
    }

    return cellIndices.contains { index in
      geometry.cornerNeighbors(of: index).contains { raw[$0] == playerTag }
    }
  }

  public static func hasAnyLegalMove(for playerId: PlayerID, state: GameState) -> Bool {
    guard let remaining = state.remainingPieces[playerId], !remaining.isEmpty else { return false }
    let frontier = PlacementFrontier(state: state, playerId: playerId)
    if frontier.anchors.isEmpty { return false }

    for pieceId in remaining {
      guard let piece = PieceLibrary.pieceById[pieceId], piece.edition == state.edition else { continue }
      for variant in piece.variants {
        var triedOrigins = Set<Int>()
        for anchor in frontier.anchors {
          for cell in variant {
            let origin = BoardPoint(x: anchor.x - cell.x, y: anchor.y - cell.y)
            guard triedOrigins.insert(PlacementFrontier.originKey(origin)).inserted else { continue }
            if frontier.fits(variant: variant, origin: origin) {
              return true
            }
          }
        }
      }
    }
    return false
  }
}

/// Where a player's next piece can go, precomputed once per position.
///
/// A placement is legal exactly when it covers at least one anchor and every cell is playable, empty and not
/// edge-adjacent to the player's own pieces (`fits`).
public struct PlacementFrontier: Sendable {
  public let geometry: BoardGeometry
  public let isFirstMove: Bool
  /// Empty cells a new piece must cover one of: starting points on the first move, otherwise the cells touching the
  /// player's pieces only at a corner.
  public let anchors: [BoardPoint]
  private let rawCells: [UInt8]
  private let edgeOfOwned: [Bool]

  public init(state: GameState, playerId: PlayerID) {
    let geometry = state.geometry
    let raw = state.board.rawCells
    let playerTag = playerId.compactIndex
    self.geometry = geometry

    guard raw.count == geometry.cellCount else {
      self.isFirstMove = false
      self.anchors = []
      self.rawCells = raw
      self.edgeOfOwned = []
      return
    }
    self.rawCells = raw

    var edgeOfOwned = Array(repeating: false, count: raw.count)
    var hasOwnCell = false
    for index in raw.indices where raw[index] == playerTag {
      hasOwnCell = true
      for neighbor in geometry.edgeNeighbors(of: index) {
        edgeOfOwned[neighbor] = true
      }
    }
    self.edgeOfOwned = edgeOfOwned
    self.isFirstMove = !hasOwnCell

    if !hasOwnCell {
      self.anchors = state.startingPoints(for: playerId).filter {
        geometry.contains($0) && raw[geometry.index(of: $0)] == 0
      }
      return
    }

    var anchors: [BoardPoint] = []
    var seen = Array(repeating: false, count: raw.count)
    for index in raw.indices where raw[index] == playerTag {
      for corner in geometry.cornerNeighbors(of: index)
      where raw[corner] == 0 && !edgeOfOwned[corner] && !seen[corner] {
        seen[corner] = true
        anchors.append(geometry.point(at: corner))
      }
    }
    self.anchors = anchors
  }

  /// Whether `variant` anchored at `origin` lies on playable, empty cells that do not share an edge with the
  /// player's pieces. Covering an anchor is the caller's job.
  public func fits(variant: [BoardPoint], origin: BoardPoint) -> Bool {
    guard !edgeOfOwned.isEmpty, geometry.isValidOrigin(origin) else { return false }
    for cell in variant {
      let point = BoardPoint(x: cell.x + origin.x, y: cell.y + origin.y)
      guard geometry.contains(point) else { return false }
      let index = geometry.index(of: point)
      if rawCells[index] != 0 || edgeOfOwned[index] { return false }
    }
    return true
  }

  /// Collision-free key for origins within a few cells of the board (origins can be slightly negative).
  public static func originKey(_ origin: BoardPoint) -> Int {
    (origin.y + 64) * 256 + (origin.x + 64)
  }
}
