import KadoAI
import KadoRules

#if NETWORK
  import KadoNeural
#endif
@main
struct Footprint {
  static func main() async throws {
    let position = Position()
    let opponent = Opponent(level: Level(rawValue: 24)!)
    let move = try await opponent.chooseMove(in: position, seed: 42)
    print(String(describing: move))
    #if NETWORK
      let model = try await KadoNetwork.prewarm()
      try await model.withOpponents(parallelism: 1) {
        let challenger = Opponent(level: .strongest)
        let selection = try await challenger.chooseMove(in: position, seed: 42)
        print(String(describing: selection))
      }
    #endif
  }
}
