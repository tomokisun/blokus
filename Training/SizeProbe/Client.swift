import KadoAI
import KadoRules

#if NETWORK
  import KadoNeural
#endif
@main
struct Footprint {
  static func main() async throws {
    let position = Position()
    let opponent = Opponent(level: .strongest)
    let move = try await opponent.chooseMove(in: position, seed: 42)
    print(String(describing: move))
    #if NETWORK
      let model = try await KadoNetwork.prewarm()
      let challenger = NeuralOpponent(level: .defend, evaluator: model)
      let selection = try await challenger.chooseMove(in: position, seed: 42)
      print(String(describing: selection))
    #endif
  }
}
