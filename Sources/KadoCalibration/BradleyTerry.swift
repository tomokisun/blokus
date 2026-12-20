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

  func supportsExtension(after fixedCount: Int) -> Bool {
    guard (1..<ratings.count).contains(fixedCount), gapErrors.count == ratings.count - 1 else {
      return false
    }
    return (fixedCount..<ratings.count).allSatisfy { index in
      let error = gapErrors[index - 1]
      if index >= 26 {
        let gap = ratings[index] - ratings[index - 1]
        let lowerLimit = gap - 1.96 * error
        let level = index + 1
        return gap >= 50 && (level >= 29 ? lowerLimit > 25 : lowerLimit >= 25)
      }
      let gap = gaps[index - 1]
      return gap >= 40 && Double(gap) > 1.96 * error
    }
  }
}

enum BradleyTerry {
  static func fit(matches: [Match], scores: [Scores], anchors: [Int]) throws -> RatingFit {
    guard matches.count == scores.count else { throw CalibrationError.insufficientResults }
    let games = zip(matches, scores).map { match, final in
      var pairs = [Comparison]()
      for a in Player.allCases {
        for b in Player.allCases where b.rawValue > a.rawValue {
          let i = match.levels[a].rawValue - 1
          let j = match.levels[b].rawValue - 1
          if i == j { continue }
          let result = final.pairwisePoints(for: a, against: b)
          pairs.append(Comparison(first: i, second: j, result: result))
        }
      }
      return pairs
    }
    return try fit(games, count: Level.allCases.count, anchors: anchors)
  }

  static func fit(_ games: [[Comparison]], count: Int, anchors: [Int] = [800]) throws -> RatingFit {
    guard anchors.first == 800, anchors.count < count else {
      throw CalibrationError.insufficientResults
    }
    let scale = 400.0 / log(10.0)
    let free = anchors.count..<count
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
    var logStrength = anchors.map { (Double($0) - 800) / scale }
    logStrength += Array(repeating: logStrength.last!, count: free.count)
    for _ in 0..<60 {
      var information = empty
      var gradient = zeros
      for i in anchors.indices { information[i][i] = 1 }
      for i in 0..<count {
        for j in max(i + 1, free.lowerBound)..<count where totals[i][j] > 0 {
          let chance = 1 / (1 + exp(logStrength[j] - logStrength[i]))
          let residual = points[i][j] - totals[i][j] * chance
          let curvature = totals[i][j] * chance * (1 - chance)
          if free.contains(i) {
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
        let errors = gapErrors(games, strength: logStrength, inverse: inverse, free: free)
        return RatingFit(
          ratings: logStrength.map { 800 + $0 * scale }, gapErrors: errors.map { $0 * scale })
      }
      for i in free { logStrength[i] += step[i] / max(1.0, largest / 3) }
    }
    throw CalibrationError.insufficientResults
  }

  private static func gapErrors(
    _ games: [[Comparison]], strength: [Double], inverse: [[Double]], free: Range<Int>
  ) -> [Double] {
    var variances = Array(repeating: 0.0, count: strength.count - 1)
    for pairs in games {
      var errors = Array(repeating: 0.0, count: strength.count)
      for pair in pairs {
        let probability = 1 / (1 + exp(strength[pair.second] - strength[pair.first]))
        let residual = pair.result - probability
        errors[pair.first] += residual
        errors[pair.second] -= residual
      }
      for gap in variances.indices {
        var influence = 0.0
        for j in free {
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
