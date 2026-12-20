import Foundation
import KadoRules

package enum SpatialPolicy {
  private static let base: [[Int]] = {
    var offsets = Array(repeating: Array(repeating: 0, count: 21 * 8), count: 4)
    var first = 0
    for piece in Piece.allCases {
      for (index, orientation) in piece.orientations.enumerated() {
        let move = Move(orientation: orientation, origin: Cell(row: 0, column: 0))
        for player in Player.allCases {
          let screen = BoardPerspective(player).screen(move)
          let channel = first + piece.orientations.firstIndex(of: screen.orientation)!
          offsets[player.rawValue][Int(piece.rawValue) * 8 + index] =
            channel * 400 + screen.origin.row * 20 + screen.origin.column
        }
      }
      first += piece.orientations.count
    }
    precondition(first == 91)
    return offsets
  }()

  package static func action(_ placement: Placement, player: Player) -> Int {
    let cell = placement.move.origin
    let key = base[player.rawValue][Int(placement.catalogueIndex >> 9)]
    return switch player {
    case .blue: key + cell.row * 20 + cell.column
    case .yellow: key - cell.column * 20 + cell.row
    case .red: key - cell.row * 20 - cell.column
    case .green: key + cell.column * 20 - cell.row
    }
  }

  private static let rewards = [1.0, 0.34, 0.12, 0.0]

  static func utilities(_ output: [Float], player: Player) -> SIMD4<Double> {
    var values = SIMD4<Double>.zero
    for relative in 0..<4 {
      let begin = SpatialOutput.places + 4 * relative
      let logits = output[begin..<(begin + 4)]
      let peak = logits.max()!
      var sum = 0.0
      var value = 0.0
      for (rank, weight) in rewards.enumerated() {
        let probability = exp(Double(output[begin + rank] - peak))
        sum += probability
        value += probability * weight
      }
      let margin = Double(output[SpatialOutput.margins + relative])
      let index = (relative + player.rawValue) % 4
      let mean = value / sum
      values[index] = mean + 0.002 * tanh(margin)
    }
    return values
  }

  static func result(_ scores: Scores) -> SIMD4<Double> {
    var values = SIMD4<Double>.zero
    let mean = Double(Player.allCases.reduce(0) { $0 + scores[$1] }) / 4
    for player in Player.allCases {
      let start = Player.allCases.count { scores[$0] > scores[player] }
      let ties = Player.allCases.count { scores[$0] == scores[player] }
      let value = rewards[start..<(start + ties)].reduce(0.0, +)
      values[player.rawValue] =
        value / Double(ties) + 0.002 * tanh((Double(scores[player]) - mean) / 12)
    }
    return values
  }
}
