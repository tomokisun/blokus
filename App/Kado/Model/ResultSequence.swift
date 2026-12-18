import KadoRules

struct ResultSequence: Equatable {
  enum Moment: Equatable {
    case reveal(Player)
    case count(Player)
    case rating(Int)
    case finish
  }

  struct Beat: Equatable {
    let time: Int
    let moment: Moment
    let cue: HapticCue
  }

  let beats: [Beat]

  init(standings: [Player], won: Bool, change: Int?) {
    var beats = [Beat]()
    var time = Rhythm.rankLead
    for player in standings.reversed() {
      beats.append(Beat(time: time, moment: .reveal(player), cue: .rank))
      beats.append(Beat(time: time + Rhythm.countTick, moment: .count(player), cue: .score))
      time += Rhythm.rankStep
    }
    if !standings.isEmpty { time += Rhythm.ratingLead - Rhythm.rankStep }
    if let change, change != 0 {
      let ticks = min(6, abs(change))
      for tick in 1...ticks {
        let delta = Int((Double(change) * Double(tick) / Double(ticks)).rounded())
        beats.append(Beat(time: time, moment: .rating(delta), cue: .rating))
        time += Rhythm.ratingTick
      }
    }
    beats.append(Beat(time: time + Rhythm.finishLead, moment: .finish, cue: won ? .win : .finish))
    self.beats = beats
  }
}
