import ComposableArchitecture
import Domain

@Reducer
public struct NewGame {
  @ObservableState
  public struct State: Equatable {
    public var showHighlight: Bool
    public var aiPlayerCount: Int
    public var edition: GameEdition

    public init(showHighlight: Bool = true, aiPlayerCount: Int = 3, edition: GameEdition = .classic) {
      self.showHighlight = showHighlight
      self.aiPlayerCount = aiPlayerCount
      self.edition = edition
    }
  }

  public enum Action: BindableAction {
    case binding(BindingAction<State>)
    case startGameButtonTapped
    case delegate(Delegate)

    public enum Delegate {
      case startGame(showHighlight: Bool, aiPlayerCount: Int, edition: GameEdition)
    }
  }

  public init() {}

  public var body: some Reducer<State, Action> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding:
        return .none

      case .startGameButtonTapped:
        return .send(.delegate(.startGame(
          showHighlight: state.showHighlight,
          aiPlayerCount: state.aiPlayerCount,
          edition: state.edition
        )))

      case .delegate:
        return .none
      }
    }
  }
}
