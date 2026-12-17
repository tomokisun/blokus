import Foundation
import KadoAI
import KadoRules

struct Comparison: Sendable {
  let first: Int
  let second: Int
  let result: Double
}

struct RatingFit {
  let ratings: [Double]
  let gapErrors: [Double]

  var rounded: [Int] { ratings.map { Int($0.rounded()) } }

  var gaps: [Int] {
    zip(rounded.dropFirst(), rounded).map(-)
  }
}

enum BradleyTerry {
  static func fit(matches: [Match], scores: [Scores]) throws -> RatingFit {
    let games = zip(matches, scores).map { match, final in
      var pairs = [Comparison]()
      for a in Player.allCases {
        for b in Player.allCases where b.rawValue > a.rawValue {
          let i = match.levels[a].rawValue - 1
          let j = match.levels[b].rawValue - 1
          if i == j { continue }
          let result = final[a] == final[b] ? 0.5 : (final[a] > final[b] ? 1.0 : 0.0)
          pairs.append(Comparison(first: i, second: j, result: result))
        }
      }
      return pairs
    }
    return try fit(games, count: Level.allCases.count)
  }

  static func fit(_ games: [[Comparison]], count: Int) throws -> RatingFit {
    let zeros = Array(repeating: 0.0, count: count)
    let empty = Array(repeating: zeros, count: count)
    var totals = empty
    var points = empty
    for pair in games.joined() {
      let i = min(pair.first, pair.second)
      let j = max(pair.first, pair.second)
      totals[i][j] += 1
      points[i][j] += pair.first == i ? pair.result : 1 - pair.result
    }
    var logStrength = zeros
    for _ in 0..<60 {
      var information = empty
      var gradient = zeros
      information[0][0] = 1
      for i in 0..<count {
        for j in (i + 1)..<count where totals[i][j] > 0 {
          let chance = 1 / (1 + exp(logStrength[j] - logStrength[i]))
          let residual = points[i][j] - totals[i][j] * chance
          let curvature = totals[i][j] * chance * (1 - chance)
          if i != 0 {
            gradient[i] += residual
            information[i][i] += curvature
            information[i][j] -= curvature
            information[j][i] -= curvature
          }
          gradient[j] -= residual
          information[j][j] += curvature
        }
      }
      let inverse = try invert(information)
      let step = inverse.map { row in zip(row, gradient).reduce(0.0) { $0 + $1.0 * $1.1 } }
      let largest = step.map(abs).max()!
      if largest < 1e-8 {
        let scale = 400.0 / log(10.0)
        let errors = gapErrors(games, strength: logStrength, inverse: inverse)
        return RatingFit(
          ratings: logStrength.map { 800 + $0 * scale }, gapErrors: errors.map { $0 * scale })
      }
      for i in 1..<count { logStrength[i] += step[i] / max(1.0, largest / 3) }
    }
    throw CalibrationError.insufficientResults
  }

  private static func gapErrors(
    _ games: [[Comparison]], strength: [Double], inverse: [[Double]]
  ) -> [Double] {
    var variances = Array(repeating: 0.0, count: strength.count - 1)
    for pairs in games {
      var errors = Array(repeating: 0.0, count: strength.count)
      for pair in pairs {
        let probability = 1 / (1 + exp(strength[pair.second] - strength[pair.first]))
        let residual = pair.result - probability
        if pair.first != 0 { errors[pair.first] += residual }
        if pair.second != 0 { errors[pair.second] -= residual }
      }
      for gap in variances.indices {
        var influence = 0.0
        for j in 1..<strength.count {
          influence += (inverse[gap + 1][j] - inverse[gap][j]) * errors[j]
        }
        variances[gap] += influence * influence
      }
    }
    return variances.map(sqrt)
  }

  private static func invert(_ matrix: [[Double]]) throws -> [[Double]] {
    let count = matrix.count
    var left = matrix
    var right = Array(repeating: Array(repeating: 0.0, count: count), count: count)
    for i in 0..<count { right[i][i] = 1 }
    for pivot in 0..<count {
      let diagonal = left[pivot][pivot]
      guard diagonal > 1e-10 else { throw CalibrationError.insufficientResults }
      for col in 0..<count {
        left[pivot][col] /= diagonal
        right[pivot][col] /= diagonal
      }
      for row in 0..<count where row != pivot {
        let scale = left[row][pivot]
        for col in 0..<count {
          left[row][col] -= scale * left[pivot][col]
          right[row][col] -= scale * right[pivot][col]
        }
      }
    }
    return right
  }
}
