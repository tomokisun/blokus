struct PlayerHabits: Equatable, Codable, Sendable {
  enum CodingKeys: CodingKey { case orientations, hand, lift, tempo, guidance }

  var orientations = OrientationMemory()
  var hand = HandPreference()
  var lift = LiftPreference()
  var tempo = PlayingTempo()
  var guidance = RuleMemory.clear
}
