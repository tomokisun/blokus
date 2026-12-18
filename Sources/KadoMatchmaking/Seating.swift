import KadoAI
import KadoRules

public struct Seating: Hashable, Codable, Sendable {
  public let human: Player
  public let rival: Player
  public let firstOther: Player
  public let secondOther: Player

  public init(human: Player) {
    self.human = human
    firstOther = human.next
    rival = firstOther.next
    secondOther = rival.next
  }

  public init(human: Player, using random: inout some RandomNumberGenerator) {
    let opponents = Player.allCases.filter { $0 != human }.shuffled(using: &random)
    self.human = human
    firstOther = opponents[0]
    rival = opponents[1]
    secondOther = opponents[2]
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    human = try values.decode(Player.self, forKey: .human)
    rival = try values.decode(Player.self, forKey: .rival)
    firstOther = try values.decode(Player.self, forKey: .firstOther)
    secondOther = try values.decode(Player.self, forKey: .secondOther)
    guard Set([human, rival, firstOther, secondOther]).count == Player.allCases.count else {
      throw DecodingError.dataCorruptedError(
        forKey: .human, in: values, debugDescription: "A colour occupies two seats")
    }
  }
}

public struct SeatCycle: Equatable, Codable, Sendable {
  public private(set) var next: Seating
  private var remaining: [Player] = []

  public init() {
    var random = SystemRandomNumberGenerator()
    self.init(using: &random)
  }

  public init(using random: inout some RandomNumberGenerator) {
    next = Seating(human: .blue, using: &random)
  }

  #if DEBUG
    public init(previewSeed: UInt64, after last: Player? = nil) {
      var random = RandomStream(seed: previewSeed)
      if let last { self.init(after: last, using: &random) } else { self.init(using: &random) }
    }
  #endif

  public init(after last: Player, using random: inout some RandomNumberGenerator) {
    let first = Player.allCases.filter { $0 != last }.randomElement(using: &random)!
    remaining = Player.allCases.filter { $0 != first }.shuffled(using: &random)
    next = Seating(human: first, using: &random)
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    next = try values.decode(Seating.self, forKey: .next)
    remaining = try values.decode([Player].self, forKey: .remaining)
    guard Set(remaining).count == remaining.count, !remaining.contains(next.human) else {
      throw DecodingError.dataCorruptedError(
        forKey: .remaining, in: values, debugDescription: "Duplicate colour in seat cycle")
    }
  }

  @discardableResult
  public mutating func deal(using random: inout some RandomNumberGenerator) -> Seating {
    let result = next
    if let player = remaining.popLast() {
      next = Seating(human: player, using: &random)
    } else {
      self = SeatCycle(after: result.human, using: &random)
    }
    return result
  }
}
