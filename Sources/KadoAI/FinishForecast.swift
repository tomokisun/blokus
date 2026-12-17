import KadoRules

struct FinishForecast {
  let player: Player
  let seed: UInt64
  let trials: Int

  func value(from node: Position) throws -> Double {
    var total = 0.0
    var stream = RandomStream(seed: seed)
    for sample in 0..<trials {
      var trial = node
      var random = RandomStream(seed: stream.next())
      while let mover = trial.turn {
        let temperature = sample == 0 ? 0.0 : (player == mover ? 0.09 : 0.45)
        let reply = try Choice.reply(in: trial, for: mover) {
          temperature == 0 ? 0 : temperature * random.gumbel()
        }
        trial.playGenerated(reply.placement)
      }
      total += utility(trial.finalScores!)
    }
    return total / Double(trials)
  }

  private func utility(_ scores: Scores) -> Double {
    var value = Double(scores[player])
    for opponent in Player.allCases where opponent != player {
      value += 0.8 * scores.pairwisePoints(for: player, against: opponent)
      value -= 0.09 * Double(scores[opponent])
    }
    return value
  }
}
