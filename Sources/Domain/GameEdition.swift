/// The Blokus board and piece family a game is played with.
public enum GameEdition: String, Codable, Hashable, Sendable, CaseIterable {
  /// 20x20 square grid, 21 polyomino pieces; each player starts in their own corner.
  case classic
  /// Blokus Trigon: a hexagonal board of triangles, 22 polyiamond pieces and six starting points shared by all players.
  case trigon
}
