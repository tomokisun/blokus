import Foundation

public struct GameState: Codable, Hashable, Sendable {
  public static let schemaVersion = 5
  public static let rulesVersion = 1
  public static let hashSpecVersion = 1
  public static let scoringVersion = 1

  public let gameId: GameID
  public let schemaVersion: Int
  public let createdAt: Date
  public var phase: GamePhase
  public var authority: CoordinationAuthority
  public var localAuthorityMode: Bool
  public var players: [Player]
  public var turnOrder: [PlayerID]
  public var activeIndex: Int
  public var board: Board
  public var remainingPieces: [PlayerID: Set<String>]
  public var consecutivePasses: Int
  public var expectedSeq: Int
  public var coordinationSeq: Int
  public var stateFingerprint: String
  public var snapshotSeq: Int
  public var lastAppliedEventId: UUID?
  public var stateHashChain: StateHashChain
  public var repairContext: RepairContext
  public var eventGaps: [EventGap]
  /// `nil` means classic, so games saved before editions existed still decode.
  private var storedEdition: GameEdition?

  private enum CodingKeys: String, CodingKey {
    case gameId, schemaVersion, createdAt, phase, authority, localAuthorityMode, players, turnOrder, activeIndex
    case board, remainingPieces, consecutivePasses, expectedSeq, coordinationSeq, stateFingerprint, snapshotSeq
    case lastAppliedEventId, stateHashChain, repairContext, eventGaps
    case storedEdition = "edition"
  }

  public init(
    gameId: GameID,
    players: [PlayerID],
    authorityId: PlayerID,
    aiPlayerIds: Set<PlayerID> = [],
    now: Date = .init(),
    localAuthorityMode: Bool = true,
    edition: GameEdition = .classic
  ) {
    self.gameId = gameId
    self.storedEdition = edition == .classic ? nil : edition
    self.schemaVersion = GameState.schemaVersion
    self.createdAt = now
    self.phase = players.count < 2 ? .waiting : .playing
    self.authority = CoordinationAuthority(
      coordinationAuthorityId: authorityId,
      coordinationEpoch: 1,
      effectiveAt: now
    )
    self.localAuthorityMode = localAuthorityMode
    self.turnOrder = players
    self.activeIndex = 0
    self.players = players.enumerated().map { index, playerId in
      Player(id: playerId, index: index, name: playerId.rawValue, isAI: aiPlayerIds.contains(playerId))
    }
    self.board = Board(geometry: BoardGeometry.geometry(for: edition, playerCount: players.count))
    let allPieceIds = Set(PieceLibrary.pieces(for: edition).map(\.id))
    self.remainingPieces = Dictionary(uniqueKeysWithValues: players.map { ($0, allPieceIds) })
    self.consecutivePasses = 0
    self.expectedSeq = 0
    self.coordinationSeq = 0
    self.snapshotSeq = 0
    self.lastAppliedEventId = nil
    self.stateFingerprint = ""
    self.stateHashChain = StateHashChain(prevChainHash: "", lastChainHash: "")
    self.repairContext = RepairContext(retryCount: 0, firstFailureAt: nil, lastFailureAt: nil, consecutiveFailureCount: 0)
    self.eventGaps = []
    self.stateFingerprint = computeStateFingerprint()
  }

  public var edition: GameEdition {
    storedEdition ?? .classic
  }

  /// Board layout for this game's edition and player count.
  public var geometry: BoardGeometry {
    BoardGeometry.geometry(for: edition, playerCount: turnOrder.count)
  }

  public var activePlayerId: PlayerID {
    turnOrder[activeIndex]
  }

  public var activePlayerIsAI: Bool {
    players[activeIndex].isAI
  }

  public func boardPoint(for index: Int) -> BoardPoint {
    board.point(at: index)
  }

  /// Classic starting corner of `playerId`.
  public func playerCorner(_ playerId: PlayerID) -> BoardPoint {
    guard let idx = turnOrder.firstIndex(of: playerId) else { return BoardPoint(x: 0, y: 0) }
    return BoardConstants.playerStartCorners[idx % 4]
  }

  /// Cells the first piece of `playerId` may cover: their own corner in classic,
  /// any starting point not yet covered in trigon.
  public func startingPoints(for playerId: PlayerID) -> [BoardPoint] {
    switch edition {
    case .classic:
      return [playerCorner(playerId)]
    case .trigon:
      return geometry.sharedStartingPoints.filter { board[$0] == nil }
    }
  }

  public func hasPlacedPiece(for playerId: PlayerID) -> Bool {
    board.contains(where: { $0 == playerId })
  }

  public func canPlace(pieceId: String, variantId: Int, origin: BoardPoint, playerId: PlayerID) -> Bool {
    PlacementValidator.canPlace(pieceId: pieceId, variantId: variantId, origin: origin, playerId: playerId, state: self)
  }

  public func hasAnyLegalMove(for playerId: PlayerID) -> Bool {
    PlacementValidator.hasAnyLegalMove(for: playerId, state: self)
  }

  public mutating func apply(action: CommandAction, by playerId: PlayerID) -> SubmitRejectReason? {
    switch action {
    case .pass:
      guard !hasAnyLegalMove(for: playerId) else { return .illegalPass }
      consecutivePasses += 1

    case let .place(pieceId: pieceId, variantId: variantId, origin: origin):
      guard let piece = PieceLibrary.pieceById[pieceId] else { return .invalidPlacement }
      let remaining = remainingPieces[playerId, default: []]
      guard remaining.contains(pieceId) else { return .invalidPlacement }
      guard canPlace(pieceId: pieceId, variantId: variantId, origin: origin, playerId: playerId) else { return .invalidPlacement }
      guard let pieceVariant = piece.variants[safe: variantId] else { return .invalidPlacement }
      for point in pieceVariant {
        let boardPoint = BoardPoint(x: point.x + origin.x, y: point.y + origin.y)
        board[boardPoint] = playerId
      }
      remainingPieces[playerId] = remaining.subtracting([pieceId])
      consecutivePasses = 0
    }

    advanceTurn()
    return nil
  }

  /// Apply without validation. For use in MCTS simulations where moves are already known to be legal.
  public mutating func applyUnchecked(action: CommandAction, by playerId: PlayerID) {
    switch action {
    case .pass:
      consecutivePasses += 1

    case let .place(pieceId: pieceId, variantId: variantId, origin: origin):
      guard let piece = PieceLibrary.pieceById[pieceId],
            let pieceVariant = piece.variants[safe: variantId] else { return }
      for point in pieceVariant {
        let boardPoint = BoardPoint(x: point.x + origin.x, y: point.y + origin.y)
        board[boardPoint] = playerId
      }
      remainingPieces[playerId] = remainingPieces[playerId, default: []].subtracting([pieceId])
      consecutivePasses = 0
    }

    activeIndex = (activeIndex + 1) % max(1, turnOrder.count)
    if consecutivePasses >= turnOrder.count {
      phase = .finished
    }
  }

  private mutating func advanceTurn() {
    activeIndex = (activeIndex + 1) % max(1, turnOrder.count)
    if consecutivePasses >= turnOrder.count {
      phase = .finished
    }
    expectedSeq += 1
    coordinationSeq += 1
    stateFingerprint = computeStateFingerprint()
  }

  public mutating func beginRepair(_ now: Date) {
    phase = .repair
    if repairContext.firstFailureAt == nil {
      repairContext.firstFailureAt = now
    }
    repairContext.lastFailureAt = now
    repairContext.consecutiveFailureCount += 1
    repairContext.retryCount += 1
  }

  public mutating func beginReadOnly(_ now: Date) {
    phase = .readOnly
    if repairContext.firstFailureAt == nil {
      repairContext.firstFailureAt = now
    }
    repairContext.lastFailureAt = now
    repairContext.consecutiveFailureCount += 1
  }

  public func computeStateFingerprint() -> String {
    var writer = CanonicalWriter()
    for idx in board.indices {
      let marker = board[idx].flatMap({ turnOrder.firstIndex(of: $0).map { $0 + 1 } }) ?? 0
      writer.appendUInt8(UInt8(marker))
    }
    writer.appendUInt32(UInt32(activeIndex))
    writer.appendUInt32(UInt32(consecutivePasses))
    writer.appendUInt32(UInt32(expectedSeq))
    writer.appendUInt32(UInt32(coordinationSeq))
    writer.appendUInt32(UInt32(turnOrder.count))
    for pieceOwner in turnOrder {
      writer.appendUInt32(UInt32(remainingPieces[pieceOwner, default: []].count))
    }
    if edition != .classic {
      writer.appendString(edition.rawValue)
    }
    return writer.data.sha256().hexString
  }

  public static func initial(
    gameId: GameID,
    players: [PlayerID],
    authorityId: PlayerID,
    edition: GameEdition = .classic
  ) -> GameState {
    GameState(gameId: gameId, players: players, authorityId: authorityId, edition: edition)
  }
}
