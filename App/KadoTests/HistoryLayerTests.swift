import KadoMatchmaking
import KadoRules
import SwiftUI
import Testing

@testable import Kado

@MainActor
struct HistoryLayerTests {
  @Test(arguments: [false, true])
  func aTurnAppendsOneTileAndOnlyTheNewArrivalCanMove(_ reduced: Bool) throws {
    let target = PiecesView()
    let artwork = BoardArtwork()
    let finish = BoardArtwork.Finish(scheme: .light, contrast: .standard, scale: 3)
    var match = Match(table: PlayerProfile().nextTable, seed: 1)
    func show(unit: CGFloat = 20, clearing: Bool = false) {
      let surface = HistoryLayer(
        moves: match.history, human: match.human, unit: unit, animatedFrom: 1, speed: .normal,
        clearing: clearing)
      target.update(surface, artwork: artwork, finish: finish, reduced: reduced)
    }
    try match.play(try #require(match.position.legalMoves().first { $0.piece == .v5 }))
    show()
    let first = try #require(target.layer.sublayers?.first)
    #expect(first.frame == CGRect(x: 0, y: 340, width: 60, height: 60))
    #expect(first.animation(forKey: "settle") == nil)
    try match.play(try #require(match.position.legalMoves().first { $0.piece == .l5 }))
    show()
    let arrival = try #require(target.layer.sublayers?.last)
    #expect(target.layer.sublayers?.count == 2)
    #expect(target.layer.sublayers?.first === first)
    let finishGhost = try #require(arrival.animation(forKey: "fade") as? CABasicAnimation)
    #expect(finishGhost.fromValue as? Float == 0.88)
    #expect((arrival.animation(forKey: "settle") == nil) == reduced)
    let wave = try #require(arrival.sublayers?.last)
    let lights = try #require(wave.sublayers)
    #expect(lights.count == 5)
    let pulses = try lights.map {
      try #require($0.animation(forKey: "ripple") as? CAAnimationGroup)
    }
    #expect(pulses.allSatisfy { $0.animations?.count == (reduced ? 1 : 2) })
    for index in 1..<pulses.count {
      let lag = pulses[index].beginTime - pulses[0].beginTime
      #expect(abs(lag * 1000 - Double(Rhythm.ripple(index - 1))) < 0.01)
    }
    show()
    #expect(target.layer.sublayers?.last === arrival)
    show(unit: 16)
    #expect(target.layer.sublayers?.first?.frame == CGRect(x: 0, y: 272, width: 48, height: 48))
    #expect(target.layer.sublayers?.last?.animation(forKey: "settle") == nil)
    show(unit: 16, clearing: true)
    #expect(target.layer.sublayers?.allSatisfy { $0.opacity == 0 } == true)
    show(unit: 16)
    #expect(target.layer.sublayers?.allSatisfy { $0.opacity == 1 } == true)
  }
}
