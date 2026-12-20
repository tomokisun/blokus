import Domain
import Foundation

public struct LegalMoveGenerator: Sendable {
  private struct PieceInfo: Sendable {
    var id: String
    var cellCount: Int
    var variants: [[BoardPoint]]
  }

  private struct ScoredMove {
    var action: CommandAction
    var score: Double
  }

  /// Pieces of each edition, largest first.
  private static let orderedPieceInfos: [GameEdition: [PieceInfo]] = {
    Dictionary(uniqueKeysWithValues: GameEdition.allCases.map { edition in
      let infos = PieceLibrary.pieces(for: edition)
        .map { piece in
          PieceInfo(
            id: piece.id,
            cellCount: piece.baseCells.count,
            variants: piece.variants
          )
        }
        .sorted { lhs, rhs in
          if lhs.cellCount == rhs.cellCount {
            return lhs.id < rhs.id
          }
          return lhs.cellCount > rhs.cellCount
        }
      return (edition, infos)
    })
  }()

  public init() {}

  public func legalMoves(
    for state: GameState,
    playerId: PlayerID,
    maxCount: Int?
  ) -> [CommandAction] {
    guard state.phase == .playing || state.phase == .repair else { return [] }
    guard let remaining = state.remainingPieces[playerId], !remaining.isEmpty else {
      return [.pass]
    }

    // Anchors are the starting points on the first move, otherwise the cells touching the player's pieces only at a corner.
    let frontier = PlacementFrontier(state: state, playerId: playerId)
    if frontier.anchors.isEmpty {
      return [.pass]
    }

    let geometry = frontier.geometry
    var scoredMoves: [ScoredMove] = []
    scoredMoves.reserveCapacity(128)

    for info in Self.orderedPieceInfos[state.edition, default: []] {
      guard remaining.contains(info.id) else { continue }
      for variantId in info.variants.indices {
        let variant = info.variants[variantId]
        var triedOrigins = Set<Int>()

        for anchor in frontier.anchors {
          for cell in variant {
            let origin = BoardPoint(x: anchor.x - cell.x, y: anchor.y - cell.y)
            guard triedOrigins.insert(PlacementFrontier.originKey(origin)).inserted else { continue }
            guard frontier.fits(variant: variant, origin: origin) else { continue }

            let score = Double(info.cellCount) * 100 - geometry.distanceFromCenter(origin)
            scoredMoves.append(
              ScoredMove(
                action: .place(pieceId: info.id, variantId: variantId, origin: origin),
                score: score
              )
            )
          }
        }
      }
    }

    if scoredMoves.isEmpty {
      return [.pass]
    }

    scoredMoves.sort { lhs, rhs in
      if lhs.score == rhs.score {
        return lhs.action.aiActionKey < rhs.action.aiActionKey
      }
      return lhs.score > rhs.score
    }

    if let maxCount, maxCount > 0, scoredMoves.count > maxCount {
      return Array(scoredMoves.prefix(maxCount).map(\.action))
    }
    return scoredMoves.map(\.action)
  }
}
