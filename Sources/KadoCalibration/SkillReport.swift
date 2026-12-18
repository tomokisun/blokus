import Foundation
import KadoAI
import KadoMatchmaking

extension Array where Element == Double {
  var mean: Double { reduce(0, +) / Double(count) }

  var standardDeviation: Double {
    let center = mean
    return sqrt(reduce(0.0) { $0 + ($1 - center) * ($1 - center) } / Double(count))
  }
}

struct ErrorSummary {
  let median: Double
  let p80: Double
  let within75: Double

  init(_ errors: [Double]) {
    let sorted = errors.map(abs).sorted()
    let n = sorted.count
    median = (sorted[(n - 1) / 2] + sorted[n / 2]) / 2
    p80 = sorted[(n * 4 - 1) / 5]
    within75 = Double(sorted.count { $0 <= 75 }) / Double(n)
  }

  var row: String {
    String(format: "%6.1f %6.1f %6.2f%%", median, p80, 100 * within75)
  }
}

struct SkillReport {
  let runs: [SkillSimulation.Run]

  func printResults() {
    guard let games = runs.first?.steps.count, games >= PlayerProfile.measuringGames else { return }
    let timing = runs.flatMap { $0.steps.compactMap(\.report) }
    if !timing.isEmpty {
      print(
        "timed games", timing.count, "decisions", timing.reduce(0) { $0 + $1.decisions },
        "timeouts", timing.reduce(0) { $0 + $1.timeouts },
        "recovered", timing.reduce(0) { $0 + $1.recovered },
        "analysis errors", timing.reduce(0) { $0 + $1.errors },
        "verification mismatches", timing.reduce(0) { $0 + $1.mismatches },
        "max retry ms", timing.map(\.retryMilliseconds).max() ?? 0)
    }
    for style in ProxyStyle.allCases {
      summarize(style.rawValue, runs.filter { $0.proxy.style == style })
    }
    for level in Level.allCases {
      let sample = runs.filter { $0.proxy.level == level }
      summarize("level \(level.rawValue)", sample)
      let ladder = sample.filter { $0.proxy.style == .ladder }
      let unmodified = ErrorSummary(ladder.map { $0.steps[2].error })
      let fifth = ErrorSummary(sample.map { $0.steps[4].error })
      if games > PlayerProfile.measuringGames {
        let final = ErrorSummary(sample.map { $0.steps.last!.error })
        print("  ladder game 3", unmodified.row, "all game 5", fifth.row, "game", games, final.row)
      } else {
        print("  ladder game 3", unmodified.row, "all game 5", fifth.row)
      }
      let changes = [2, 4].map { index in
        let gaps = sample.map { $0.steps[index].rivalDifference }
        let exact = gaps.count { $0 == 0 }
        let close = gaps.count { abs($0) <= 1 }
        return "\(exact)/\(close)/\(gaps.count)"
      }
      print(
        "  next rival exact/within-one/total after games 3 and 5", changes.joined(separator: " "))
    }
    summarize("all", runs)
    print("game | combined median p80 within75 | results-only median p80 within75")
    for index in 0..<games {
      let combined = ErrorSummary(runs.map { $0.steps[index].error })
      let baseline = ErrorSummary(runs.map { $0.steps[index].baselineError })
      print(String(format: "%4d", index + 1), "|", combined.row, "|", baseline.row)
    }
    let stable = runs.flatMap { $0.steps.dropFirst(PlayerProfile.measuringGames) }
    let changes = stable.map { abs($0.change) }
    let reversals = runs.map { Self.reversals($0.steps.dropFirst(2).map(\.error)) }
    if let maximum = changes.max() {
      print("post-measuring mean/max absolute change", changes.mean, maximum)
    }
    print(
      "runs crossing both sides of +/-75 twice after game 3",
      reversals.count { $0 >= 2 }, "of", runs.count)
    let third = ErrorSummary(runs.map { $0.steps[2].error })
    print("game 3 within +/-75 in at least 80%", third.within75 >= 0.80 ? "PASS" : "MISS")
  }

  static func reversals(_ errors: [Double]) -> Int {
    var previous = 0
    var changes = 0
    for error in errors where abs(error) > 75 {
      let sign = error < 0 ? -1 : 1
      if previous != 0, previous != sign { changes += 1 }
      previous = sign
    }
    return changes
  }

  private func summarize(_ label: String, _ sample: [SkillSimulation.Run]) {
    let steps = sample.flatMap(\.steps)
    let errors = steps.compactMap(\.performanceError)
    let third = ErrorSummary(sample.map { $0.steps[2].error })
    let baseline = ErrorSummary(sample.map { $0.steps[2].baselineError })
    print(
      label, "runs", sample.count, "performance games", errors.count,
      String(format: "bias %+.1f SD %.1f", errors.mean, errors.standardDeviation),
      "game 3", third.row, "results-only", baseline.row)
    var normal = TableResults()
    var comparison = Placements()
    for step in steps {
      if let scores = step.normalScores { normal.record(scores, seating: step.seating) }
      if let scores = step.baselineNormalScores { comparison.record(scores, seating: step.seating) }
    }
    guard normal.aggregate.games > 0 else { return }
    normal.report(label + " normal")
    guard comparison.games > 0 else { return }
    print(
      "  normal", normal.aggregate.games, normal.aggregate.percentages, "results-only",
      comparison.games,
      comparison.percentages)
  }
}
