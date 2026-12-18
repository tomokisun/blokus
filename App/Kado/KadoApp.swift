import SwiftUI

@main
struct KadoApp: App {
  @State private var model: GameModel

  init() {
    #if DEBUG
      NeuralTrace.record("launch")
      _model = State(initialValue: GameModel.launch(arguments: ProcessInfo.processInfo.arguments))
    #else
      _model = State(initialValue: GameModel())
    #endif
  }

  var body: some Scene {
    WindowGroup { RootView(model: model) }
  }
}

private struct RootView: View {
  @Bindable var model: GameModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ZStack {
      Palette.paper.ignoresSafeArea()
      if let failure = model.failure {
        RecoveryView(model: model, failure: failure)
      } else if model.page == .home {
        HomeView(model: model).transition(.opacity)
      } else if let match = model.match, model.page == .finalBoard {
        FinalBoardView(match: match, finish: model.returnToResult)
          .transition(.opacity)
      } else if let match = model.match {
        GameView(model: model, match: match)
          .id(match.id)
          .accessibilityHidden(model.page == .result)
          .allowsHitTesting(model.page == .game)
        if model.page == .result, let finish = match.finish {
          ResultView(model: model, match: match, finish: finish)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
      }
    }
    #if DEBUG
      .onChange(of: model.humanTurn, initial: true) { _, ready in
        if ready, let current = model.match {
          NeuralTrace.record("input ready seat=\(current.human) moves=\(current.history.count)")
        }
      }
      .onChange(of: model.page, initial: true) { _, page in
        NeuralTrace.record("screen=\(page) humanTurn=\(model.humanTurn)")
      }
    #endif
    .task(priority: .utility) { await ComputerEngine.prepare() }
    .fontDesign(.rounded)
    .foregroundStyle(Palette.ink)
    .tint(Palette.primaryText)
    .animation(reduceMotion ? nil : .slide, value: model.page)
    .sheet(item: $model.panel) { panel in PanelView(panel: panel, model: model) }
    .onChange(of: scenePhase, initial: true) { _, phase in model.setActive(phase == .active) }
  }
}
