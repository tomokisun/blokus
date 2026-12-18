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
        for try await event in challenger.thinking(in: position, seed: 42) {
          switch event {
          case .snapshot(let state): print(state.progress, state.candidates.count)
          case .decision(let move): print(String(describing: move))
          }
        }
      }
    #endif
  }
}
